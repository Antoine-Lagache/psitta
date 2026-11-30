import 'package:psitta/domain/history/exercise_history_entry.dart';
import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/exercise/exercise_status.dart';
import 'package:psitta/domain/srs/grade.dart';
import 'package:psitta/infrastructure/persistence/dao/bank_exercise_history_dao.dart';
import 'package:psitta/infrastructure/persistence/repositories/exercise_history_repository.dart';
import 'package:sqlite_async/sqlite_async.dart' as sqlite;
import 'package:test/test.dart';

import 'support/persistence_test_database.dart';
import 'support/bank_fixture.dart';

void main() {
  late PersistenceTestDatabase testDatabase;
  late BankFixture bank;
  late sqlite.SqliteDatabase database;
  late BankExerciseHistoryDao historyDao;
  late ExerciseHistoryRepository repository;

  setUp(() async {
    testDatabase = await PersistenceTestDatabase.createTarget();
    database = testDatabase.database;
    bank = BankFixture(database);
    await bank.initialize();
    historyDao = BankExerciseHistoryDao();
    repository = ExerciseHistoryRepository(database);
  });

  tearDown(() => testDatabase.dispose());

  Future<ExerciseProgressId> createWordExercise() => bank.addExercise('word');

  Future<void> insertHistory({
    required ExerciseProgressId exerciseId,
    required Grade grade,
    required DateTime answeredAt,
    required ExerciseStatus status,
  }) async {
    await database.writeTransaction(
      (tx) => historyDao.insert(
        tx,
        ExerciseHistoryEntry(
          id: null,
          exerciseId: exerciseId,
          grade: grade,
          answeredAt: answeredAt,
          status: status,
          sentenceId: null,
        ),
      ),
    );
  }

  group('ExerciseHistoryRepository', () {
    test('maps entries and applies an exercise-scoped half-open range', () async {
      final firstExerciseId = await createWordExercise();
      final secondExerciseId = await createWordExercise();
      final start = DateTime.utc(2026, 9, 5, 9);
      final middle = start.add(const Duration(hours: 1));
      final end = start.add(const Duration(hours: 2));

      await insertHistory(
        exerciseId: firstExerciseId,
        grade: Grade.again,
        answeredAt: start,
        status: ExerciseStatus.newExercise,
      );
      await insertHistory(
        exerciseId: firstExerciseId,
        grade: Grade.good,
        answeredAt: middle,
        status: ExerciseStatus.learning,
      );
      await insertHistory(
        exerciseId: firstExerciseId,
        grade: Grade.easy,
        answeredAt: end,
        status: ExerciseStatus.toReview,
      );
      await insertHistory(
        exerciseId: secondExerciseId,
        grade: Grade.hard,
        answeredAt: middle.add(const Duration(minutes: 1)),
        status: ExerciseStatus.toReview,
      );

      final entries = await repository.getList(
        exerciseId: firstExerciseId,
        startDate: start,
        endDate: end,
      );

      expect(entries, hasLength(2));
      expect(entries.first.id, isNotNull);
      expect(entries.first.exerciseId, firstExerciseId);
      expect(entries.first.grade, Grade.good);
      expect(entries.first.status, ExerciseStatus.learning);
      expect(entries.first.answeredAt.toUtc(), middle);
      expect(entries.first.sentenceId, isNull);
      expect(entries.last.grade, Grade.again);
      expect(entries.last.answeredAt.toUtc(), start);
    });

    test('returns all exercises in reverse chronological order', () async {
      final firstExerciseId = await createWordExercise();
      final secondExerciseId = await createWordExercise();
      final earlier = DateTime.utc(2026, 9, 5, 9);
      final later = earlier.add(const Duration(minutes: 1));

      await insertHistory(
        exerciseId: firstExerciseId,
        grade: Grade.good,
        answeredAt: earlier,
        status: ExerciseStatus.newExercise,
      );
      await insertHistory(
        exerciseId: secondExerciseId,
        grade: Grade.hard,
        answeredAt: later,
        status: ExerciseStatus.toReview,
      );

      final entries = await repository.getList();

      expect(
        entries.map((entry) => entry.exerciseId),
        orderedEquals([secondExerciseId, firstExerciseId]),
      );
    });
  });
}
