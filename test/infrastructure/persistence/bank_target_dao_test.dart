import 'package:psitta/domain/history/exercise_history_entry.dart';
import 'dart:io';

import 'package:psitta/domain/exercise/exercise_resume.dart';
import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/sessions/session_result.dart';
import 'package:psitta/domain/sessions/session_type.dart';
import 'package:psitta/domain/srs/grade.dart';
import 'package:psitta/domain/srs/srs_state.dart';
import 'package:psitta/infrastructure/persistence/dao/bank_exercise_history_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/bank_session_exercise_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/bank_session_result_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/srs_state_dao.dart';
import 'package:test/test.dart';

import 'support/persistence_test_database.dart';

void main() {
  late PersistenceTestDatabase db;
  final bank = LearningBankId(1);
  final uid = CommitUid('root');
  final exercise = ExerciseProgressId(1);
  final srs = SrsStateDao();
  final history = BankExerciseHistoryDao();
  final sessions = BankSessionResultDao();
  final snapshots = BankSessionExerciseDao();

  setUp(() async {
    db = await PersistenceTestDatabase.create(migrate: false);
    final schema = File('docs/architecture/database_schema_v0.3.sql').readAsStringSync();
    await db.database.writeTransaction((tx) async {
      for (final statement in schema.split(';')) {
        if (statement.trim().isNotEmpty) await tx.execute(statement);
      }
      await tx.execute("INSERT INTO bank_commit (uid) VALUES ('root')");
      await tx.execute('''
        INSERT INTO bank_change (commit_uid, change_id, change_type, payload_json)
        VALUES ('root', 0, 'add exercise',
          '{"exercise_id": 7, "exercise_type": "word", "priority_order": 3}'),
          ('root', 1, 'add sentence', '{"sentence_id": 4}')
        ''');
      await tx.execute("INSERT INTO learning_bank VALUES (1, 'root')");
      await tx.execute("INSERT INTO exercise_progress VALUES (1, 1, 'root', 0)");
    });
  });

  tearDown(() => db.dispose());

  test('FSRS insert, update, selection and counts use local progression', () async {
    await db.database.writeTransaction((tx) async {
      await srs.insert(tx, exercise, SRSState(exerciseId: exercise));
    });
    await db.database.readTransaction((tx) async {
      expect((await srs.getById(tx, exercise))?.exerciseId, exercise);
      expect(await srs.getNewExercises(tx, bank, 10, 'word'), [exercise]);
      expect(await srs.countNewExercises(tx, bank, null), 1);
      expect(await srs.countDueExercises(tx, bank, 100, null), 0);
    });
    await db.database.writeTransaction((tx) async {
      await srs.update(
        tx,
        exercise,
        SRSState(
          exerciseId: exercise,
          lastReview: DateTime.utc(2026),
          due: DateTime.utc(2026, 1, 2),
          stability: 31,
          difficulty: 5,
        ),
      );
    });
    await db.database.readTransaction((tx) async {
      final now = DateTime.utc(2026, 1, 3).microsecondsSinceEpoch;
      expect(await srs.getDueExercises(tx, bank, now, 10, 'word'), [exercise]);
      expect(await srs.countDueExercises(tx, bank, now, 'word'), 1);
      expect(await srs.countNewExercises(tx, bank, null), 0);
      expect((await srs.countProgressByType(tx, bank))['word']?.mastered, 1);
    });
  });

  test('history preserves exact sentence reference and supports deletion', () async {
    final entry = ExerciseHistoryEntry(
      id: null,
      exerciseId: exercise,
      sentenceId: SentenceId((uid, 1)),
      grade: Grade.good,
      answeredAt: DateTime.utc(2026),
      status: ExerciseStatus.learning,
    );
    final id = await db.database.writeTransaction((tx) => history.insert(tx, entry));
    await db.database.writeTransaction((tx) => history.insertAll(tx, [entry]));
    await db.database.readTransaction((tx) async {
      expect((await history.getById(tx, id))?.sentenceId, entry.sentenceId);
      expect(await history.hasHistory(tx, exercise), isTrue);
      expect(await history.getList(tx, exerciseId: exercise), hasLength(2));
    });
    await db.database.writeTransaction((tx) async {
      await history.delete(tx, id);
      await history.deleteAll(tx, exercise);
    });
    expect(await db.countRows('exercise_history'), 0);
  });

  test('session aggregates and resumable snapshots use target foreign keys', () async {
    final result = SessionResult(
      sessionType: SessionType.wordSession,
      bankId: bank,
      commitUid: uid,
    );
    result.startedAt = DateTime.utc(2026);
    final id = await db.database.writeTransaction((tx) async {
      final id = await sessions.insert(tx, result);
      await snapshots.insertAll(tx, id, [
        ExerciseResume(exerciseId: exercise, status: ExerciseStatus.newExercise),
      ]);
      return id;
    });
    await db.database.readTransaction((tx) async {
      expect((await sessions.getById(tx, id))?.bankId, bank);
      expect((await sessions.getById(tx, id))?.commitUid, uid);
      expect((await snapshots.getAll(tx, id)).single.exerciseId, exercise);
      expect(await snapshots.getAllSessionId(tx), [id]);
      expect((await snapshots.countByStatus(tx, id)).single.exerciseCount, 1);
    });
    result.id = id;
    result.endAt = DateTime.utc(2026, 1, 2);
    result.numberOfUniqueExercisesCompleted = 1;
    await db.database.writeTransaction((tx) async {
      await sessions.update(tx, result);
      await snapshots.deleteAll(tx, id);
    });
    await db.database.readTransaction((tx) async {
      final completed = await sessions.getList(tx, completedOnly: true);
      expect(completed.single.numberOfUniqueExercisesCompleted, 1);
      expect(await snapshots.getAll(tx, id), isEmpty);
    });
    await db.database.writeTransaction((tx) => sessions.delete(tx, id));
    expect(await db.countRows('session_result'), 0);
    expect(await db.database.getAll('PRAGMA foreign_key_check'), isEmpty);
  });

  test('new selection uses priority and entity ID within the requested bank', () async {
    final second = ExerciseProgressId(2);
    final third = ExerciseProgressId(3);
    final other = ExerciseProgressId(4);
    final otherBank = LearningBankId(2);
    await db.database.writeTransaction((tx) async {
      await tx.execute('''
        INSERT INTO bank_change (commit_uid, change_id, change_type, payload_json)
        VALUES ('root', 2, 'add exercise',
          '{"exercise_id": 9, "exercise_type": "word", "priority_order": 1}'),
          ('root', 3, 'add exercise',
          '{"exercise_id": 2, "exercise_type": "word", "priority_order": 1}')
        ''');
      await tx.execute("INSERT INTO learning_bank VALUES (2, 'root')");
      await tx.execute('''
        INSERT INTO exercise_progress VALUES
          (2, 1, 'root', 2), (3, 1, 'root', 3), (4, 2, 'root', 0)
        ''');
      for (final id in [exercise, second, third, other]) {
        await srs.insert(tx, id, SRSState(exerciseId: id));
      }
    });
    await db.database.readTransaction((tx) async {
      expect(await srs.getNewExercises(tx, bank, 10, null), [third, second, exercise]);
      expect(await srs.getNewExercises(tx, bank, 2, 'word'), [third, second]);
      expect(await srs.getNewExercises(tx, bank, 10, 'sentence'), isEmpty);
      expect(await srs.getNewExercises(tx, otherBank, 10, null), [other]);
      expect(await srs.countNewExercises(tx, bank, 'word'), 3);
      expect(await srs.countNewExercises(tx, otherBank, null), 1);
      expect((await srs.countProgressByType(tx, bank))['word']?.notStarted, 3);
      expect((await srs.countProgressByType(tx, otherBank))['word']?.notStarted, 1);
    });
    await db.database.writeTransaction((tx) async {
      for (final id in [exercise, other]) {
        await srs.update(
          tx,
          id,
          SRSState(
            exerciseId: id,
            lastReview: DateTime.utc(2026),
            due: DateTime.utc(2026, 1, 2),
            stability: 31,
            difficulty: 5,
          ),
        );
      }
    });
    await db.database.readTransaction((tx) async {
      final now = DateTime.utc(2026, 1, 2).microsecondsSinceEpoch;
      expect(await srs.getDueExercises(tx, bank, now, 10, null), [exercise]);
      expect(await srs.getDueExercises(tx, otherBank, now, 10, null), [other]);
      expect(await srs.countDueExercises(tx, bank, now, 'word'), 1);
      expect(await srs.countDueExercises(tx, otherBank, now - 1, null), 0);
      expect((await srs.countProgressByType(tx, bank))['word']?.mastered, 1);
      expect((await srs.countProgressByType(tx, otherBank))['word']?.notStarted, 0);
    });
  });

  test('history filters include the start and exclude the end', () async {
    final start = DateTime.utc(2026, 1, 2);
    final end = DateTime.utc(2026, 1, 4);
    await db.database.writeTransaction((tx) async {
      for (var day = 1; day <= 4; day++) {
        await history.insert(
          tx,
          ExerciseHistoryEntry(
            id: null,
            exerciseId: exercise,
            sentenceId: null,
            grade: Grade.good,
            answeredAt: DateTime.utc(2026, 1, day),
            status: ExerciseStatus.learning,
          ),
        );
      }
    });
    await db.database.readTransaction((tx) async {
      final entries = await history.getList(
        tx,
        exerciseId: exercise,
        startDate: start.toIso8601String(),
        endDate: end.toIso8601String(),
      );
      expect(entries.map((entry) => entry.answeredAt.toUtc()), [
        DateTime.utc(2026, 1, 3),
        start,
      ]);
      expect(entries.every((entry) => entry.sentenceId == null), isTrue);
    });
  });

  test('history rejects either half of a missing sentence reference', () async {
    for (final pair in [('root', null), (null, 1)]) {
      final rows = await db.database.execute(
        '''
        INSERT INTO exercise_history (
          exercise_progress_id, sentence_commit_uid, sentence_change_id,
          grade, answered_at, status
        ) VALUES (1, ?, ?, 3, '2026-01-01T00:00:00.000Z', 2) RETURNING id
        ''',
        [pair.$1, pair.$2],
      );
      final id = ExerciseHistoryId(rows.single['id'] as int);
      await expectLater(
        db.database.readTransaction((tx) => history.getById(tx, id)),
        throwsStateError,
      );
      await db.database.writeTransaction((tx) => history.delete(tx, id));
    }
  });

  test('failed snapshot insertion rolls back the entire session transaction', () async {
    await expectLater(
      db.database.writeTransaction((tx) async {
        final id = await sessions.insert(
          tx,
          SessionResult(
            sessionType: SessionType.wordSession,
            bankId: bank,
            commitUid: uid,
          ),
        );
        final resume = ExerciseResume(
          exerciseId: exercise,
          status: ExerciseStatus.newExercise,
        );
        await snapshots.insertAll(tx, id, [resume, resume]);
      }),
      throwsA(anything),
    );
    expect(await db.countRows('session_result'), 0);
    expect(await db.countRows('session_result_status_count'), 0);
    expect(await db.countRows('active_session_exercise'), 0);
    expect(await db.countRows('exercise_progress'), 1);
    expect(await db.database.getAll('PRAGMA foreign_key_check'), isEmpty);
  });
}
