import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/learning_bank/bank_change.dart';
import 'package:psitta/domain/learning_bank/bank_commit.dart';
import 'package:psitta/domain/learning_bank/session_profile.dart';
import 'package:psitta/domain/sessions/session.dart';
import 'package:psitta/domain/srs/srs_config.dart';
import 'package:psitta/infrastructure/persistence/repositories/exercise_repository.dart';
import 'package:psitta/infrastructure/persistence/repositories/learning_bank_repository.dart';
import 'package:psitta/infrastructure/persistence/repositories/session_profile_repository.dart';
import 'package:psitta/infrastructure/persistence/repositories/session_repository.dart';
import 'package:test/test.dart';

import 'support/persistence_test_database.dart';

void main() {
  late PersistenceTestDatabase db;
  late SessionProfileRepository profiles;
  late LearningBankId bankId;
  final root = CommitUid('root');

  const preset = SessionProfile(
    id: 'kana_learning',
    title: 'Kana learning',
    values: SessionProfileValues.defaults,
  );
  final custom = SessionProfile(
    id: SessionProfile.customId,
    title: 'Custom',
    values: SessionProfileValues.defaults.copyWith(maxReviewCount: 20),
  );

  BankChange change(int id, String type, Map<String, Object?> payload) => BankChange(
    ref: BankChangeRef(commitUid: root, changeId: id),
    previousChangeRef: null,
    changeType: type,
    payload: payload,
  );

  Future<Map<String, Object?>> head() => db.database.get(
    'SELECT c.* FROM learning_bank b JOIN bank_commit c ON c.uid = b.head_commit_uid',
  );

  setUp(() async {
    db = await PersistenceTestDatabase.createTarget();
    profiles = SessionProfileRepository(db.database);
    bankId = await LearningBankRepository(db.database).installRoot(
      commit: BankCommit(uid: root, parentUid: null, isFrozen: true),
      changes: [
        change(0, 'add learning bank', {
          'source_language': 'en',
          'target_language': 'ja',
          'name': 'Test',
        }),
        change(1, 'add content', {'content_id': 1, 'fields': []}),
        change(2, 'add exercise', {
          'exercise_id': 1,
          'exercise_type': 'word',
          'content_id': 1,
          'priority_order': 1,
          'training_count_max': 0,
        }),
        change(3, 'add session profile', preset.toPayload()),
        change(4, 'add session profile', custom.toPayload()),
        change(5, 'add session profile list', {
          'profile_ids': ['kana_learning', 'custom'],
          'active_profile_id': 'kana_learning',
        }),
      ],
    );
  });

  tearDown(() => db.dispose());

  test('reads the profiles of the frozen root in list order', () async {
    final loaded = await profiles.getProfiles();
    expect(loaded.profiles.map((p) => p.id), ['kana_learning', 'custom']);
    expect(loaded.active.id, 'kana_learning');
    expect(loaded.byId('custom')!.values.maxReviewCount, 20);
    expect(loaded.locallyModifiedIds, isEmpty);
    expect((await head())['uid'], root.value);
  });

  test('edits go to one draft, and each entity keeps one change in it', () async {
    await profiles.selectProfile('custom');
    final draft = await head();
    expect(draft['is_frozen'], 0);
    expect(draft['parent_uid'], root.value);

    final edited = custom.values.copyWith(
      newCounts: {'character': 1, 'word': 2, 'sentence': 3},
      hiddenExerciseTypes: {'character'},
    );
    await profiles.updateCustom(edited.copyWith(maxReviewCount: 5));
    await profiles.updateCustom(edited);
    await profiles.selectProfile('kana_learning');
    await profiles.selectProfile('custom');

    expect((await head())['uid'], draft['uid']);
    expect(await db.countRows('bank_commit'), 2);
    final changes = await db.database.getAll(
      'SELECT change_type FROM bank_change WHERE commit_uid = ? ORDER BY change_type',
      [draft['uid']],
    );
    expect(changes.map((row) => row['change_type']), [
      'update session profile',
      'update session profile list',
    ]);
    final loaded = await profiles.getProfiles();
    expect(loaded.active.values, edited);
    expect(loaded.locallyModifiedIds, {'custom'});
  });

  test('reset restores the custom values and keeps the active profile', () async {
    await profiles.selectProfile('custom');
    await profiles.updateCustom(custom.values.copyWith(maxReviewCount: 3));
    await profiles.resetCustom();

    final loaded = await profiles.getProfiles();
    expect(loaded.activeProfileId, 'custom');
    expect(loaded.active.values, custom.values);
    expect(loaded.locallyModifiedIds, isEmpty);
    // The draft stays, since sessions may reference it.
    expect((await head())['is_frozen'], 0);
  });

  test('rejects an unknown profile and leaves the bank unchanged', () async {
    await expectLater(profiles.selectProfile('missing'), throwsArgumentError);
    expect((await head())['uid'], root.value);
    expect(await db.countRows('bank_commit'), 1);
  });

  test('a session in progress continues after a profile change', () async {
    final exercises = ExerciseRepository(db.database);
    final sessions = SessionRepository(db.database, exerciseRepository: exercises);
    final exercise = (await exercises.getNewExercises(bankId, 1, null)).single;
    final session = Session(
      exercises: [exercise],
      sessionType: SessionType.wordSession,
      config: SRSConfig(),
      bankId: bankId,
      commitUid: root,
    );
    session.beginSession(DateTime.utc(2026, 12, 4, 10));
    session.intermediateResult.id = await sessions.save(session);

    await profiles.selectProfile('custom');

    await sessions.update(session);
    final resumed = await sessions.getActiveSession(
      (await sessions.getAllActiveSessionResult()).single,
      SRSConfig(),
    );
    expect(resumed.getResumeList().single.exerciseId, exercise.id);
  });
}
