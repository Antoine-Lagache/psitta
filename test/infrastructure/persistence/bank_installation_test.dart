import 'package:psitta/domain/exercise/exercise.dart';
import 'package:psitta/domain/exercise/sentence_exercise.dart';
import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/learning_bank/bank_change.dart';
import 'package:psitta/domain/learning_bank/bank_commit.dart';
import 'package:psitta/domain/sessions/session.dart';
import 'package:psitta/infrastructure/persistence/dao/media_dao.dart';
import 'package:psitta/infrastructure/persistence/models/content/media_persistence.dart';
import 'package:psitta/infrastructure/persistence/repositories/app_setting_repository.dart';
import 'package:psitta/infrastructure/persistence/repositories/exercise_repository.dart';
import 'package:psitta/infrastructure/persistence/repositories/learning_bank_repository.dart';
import 'package:psitta/infrastructure/persistence/repositories/progress_repository.dart';
import 'package:psitta/infrastructure/persistence/repositories/session_repository.dart';
import 'package:test/test.dart';

import 'support/persistence_test_database.dart';

void main() {
  late PersistenceTestDatabase db;
  late LearningBankRepository banks;
  final uid = CommitUid('official-root');
  final root = BankCommit(uid: uid, parentUid: null, isFrozen: true);

  BankChange change(int id, String type, Map<String, Object?> payload) => BankChange(
    ref: BankChangeRef(commitUid: uid, changeId: id),
    previousChangeRef: null,
    changeType: type,
    payload: payload,
  );

  final changes = [
    change(0, 'add learning bank', {
      'source_language': 'en',
      'target_language': 'ja',
      'name': 'Japanese',
    }),
    change(1, 'add content', {'content_id': 1, 'fields': []}),
    change(2, 'add sentence', {'sentence_id': 1, 'content_id': 1}),
    change(3, 'add sentence group', {
      'sentence_group_id': 1,
      'sentence_ids': [1],
    }),
    change(4, 'add exercise', {
      'exercise_id': 1,
      'exercise_type': 'sentence',
      'sentence_group_id': 1,
      'priority_order': 1,
      'training_count_max': 1,
    }),
    change(5, 'add exercise', {
      'exercise_id': 2,
      'exercise_type': 'word',
      'content_id': 1,
      'priority_order': 2,
      'training_count_max': 0,
    }),
    change(6, 'add setting', {
      'profile': 'default',
      'key': 'sessions.words.new_count',
      'value': 4,
    }),
  ];

  setUp(() async {
    db = await PersistenceTestDatabase.createTarget();
    banks = LearningBankRepository(db.database);
  });

  tearDown(() => db.dispose());

  test('installs a frozen root and all initial progress in one transaction', () async {
    final bankId = await banks.installRoot(commit: root, changes: changes);
    expect((await banks.requireSingleBank()).id, bankId);
    expect(await db.countRows('bank_commit'), 1);
    expect(await db.countRows('bank_change'), changes.length);
    expect(await db.countRows('exercise_progress'), 2);
    expect(await db.countRows('srs_state'), 2);
    final exercises = ExerciseRepository(db.database);
    final fresh = await exercises.getNewExercises(bankId, 10, null);
    expect(fresh, hasLength(2));
    expect(fresh.every((exercise) => exercise.srsState.lastReview == null), isTrue);
    expect(await db.database.getAll('PRAGMA foreign_key_check'), isEmpty);
    await expectLater(
      banks.installRoot(commit: root, changes: changes),
      throwsStateError,
    );
    expect(await db.countRows('learning_bank'), 1);
  });

  test('rolls back the entire installation if SRS initialization fails', () async {
    await db.database.execute("""
      CREATE TRIGGER reject_initial_state BEFORE INSERT ON srs_state
      BEGIN
        SELECT RAISE(ABORT, 'simulated failure');
      END
      """);
    await expectLater(
      banks.installRoot(commit: root, changes: changes),
      throwsA(anything),
    );
    for (final table in [
      'bank_commit',
      'bank_change',
      'learning_bank',
      'exercise_progress',
      'srs_state',
    ]) {
      expect(await db.countRows(table), 0, reason: table);
    }
  });

  test(
    'local preferences override the bank default without modifying the bank',
    () async {
      await banks.installRoot(commit: root, changes: changes);
      final settings = AppSettingRepository(db.database);
      const key = 'sessions.words.new_count';
      expect(await settings.get(key), isNull);
      expect(await settings.getEffective(key), '4');
      expect(await settings.getEffective('missing'), isNull);
      await settings.set(key, '7');
      expect(await settings.getEffective(key), '7');
      expect(await db.countRows('bank_change'), changes.length);
    },
  );

  test('global reset preserves bank, media and local preferences', () async {
    final bankId = await banks.installRoot(commit: root, changes: changes);
    final settings = AppSettingRepository(db.database);
    await settings.setAll({
      'appearance.theme': 'dark',
      'statistics.daily_streak.count': '5',
      'statistics.daily_streak.local_date': '2026-11-29',
    });
    final media = MediaDao();
    final mediaId = await db.database.writeTransaction(
      (tx) => media.insert(
        tx,
        MediaPersistence(path: 'old.ogg', mimeType: 'audio/ogg', size: 5, sha256: 'hash'),
      ),
    );
    await db.database.writeTransaction((tx) => media.updatePath(tx, mediaId, 'new.ogg'));
    final exercises = ExerciseRepository(db.database);
    final sessions = SessionRepository(db.database, exerciseRepository: exercises);
    final exercise =
        (await exercises.getNewExercises(bankId, 1, 'sentence')).single
            as SentenceExercise;
    final session = Session(
      exercises: [exercise],
      sessionType: SessionType.sentenceSession,
      config: SRSConfig(),
      bankId: bankId,
      commitUid: uid,
    );
    final now = DateTime.utc(2026, 11, 29);
    session.beginSession(now);
    session.intermediateResult.id = await sessions.save(session);
    session.submitAnswer(SubmittedExerciseAnswer(grade: Grade.good, answeredAt: now));
    await sessions.saveAnswerProgress(session, exercise);

    expect(await db.countRows('exercise_history'), 1);
    expect(await db.countRows('active_session_exercise'), 1);
    expect(await db.countRows('sentence_instance_progress'), 1);
    await ProgressRepository(db.database).resetAllProgress();

    final reset = (await exercises.getById(exercise.id))! as SentenceExercise;
    final initial = SRSState(exerciseId: exercise.id);
    expect(reset.status, ExerciseStatus.newExercise);
    expect(reset.srsState.step, initial.step);
    expect(reset.srsState.due, initial.due);
    expect(reset.srsState.lastReview, isNull);
    expect(reset.srsState.stability, isNull);
    final state = reset.sentences.sentences.single.state;
    expect(state.shownCount, 0);
    expect(state.accumulatedScore, 0);
    expect(state.isInLearning, isFalse);
    for (final table in [
      'exercise_history',
      'session_result',
      'session_result_status_count',
      'active_session_exercise',
    ]) {
      expect(await db.countRows(table), 0, reason: table);
    }
    expect(await db.countRows('exercise_progress'), 2);
    expect(await db.countRows('bank_change'), changes.length);
    expect(await db.countRows('learning_bank'), 1);
    expect(await settings.get('appearance.theme'), 'dark');
    expect(await settings.get('statistics.daily_streak.count'), isNull);
    expect(await settings.get('statistics.daily_streak.local_date'), isNull);
    final restoredMedia = await db.database.readTransaction(
      (tx) => media.getById(tx, mediaId),
    );
    expect(restoredMedia?.path, 'new.ogg');
    expect(restoredMedia?.sha256, 'hash');
    expect(await db.database.getAll('PRAGMA foreign_key_check'), isEmpty);
  });
}
