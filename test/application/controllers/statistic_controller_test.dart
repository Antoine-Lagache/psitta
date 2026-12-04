import 'package:psitta/infrastructure/persistence/repositories/app_setting_repository.dart';
import 'package:psitta/infrastructure/persistence/repositories/learning_bank_repository.dart';
import 'package:psitta/application/controllers/statistic_controller.dart';
import 'package:psitta/domain/answer/exercise_answer.dart';
import 'package:psitta/domain/exercise/word_exercise.dart';
import 'package:psitta/domain/sessions/session.dart';
import 'package:psitta/domain/srs/srs_config.dart';
import 'package:psitta/infrastructure/persistence/repositories/exercise_history_repository.dart';
import 'package:psitta/infrastructure/persistence/repositories/exercise_repository.dart';
import 'package:psitta/infrastructure/persistence/repositories/session_repository.dart';
import 'package:sqlite_async/sqlite_async.dart' as sqlite;
import 'package:test/test.dart';

import '../../infrastructure/persistence/support/persistence_test_database.dart';
import '../../infrastructure/persistence/support/bank_fixture.dart';

void main() {
  late PersistenceTestDatabase testDatabase;
  late BankFixture bank;
  late sqlite.SqliteDatabase database;
  late ExerciseRepository exerciseRepository;
  late SessionRepository sessionRepository;
  late StatisticController controller;

  setUp(() async {
    testDatabase = await PersistenceTestDatabase.createTarget();
    database = testDatabase.database;
    bank = BankFixture(database);
    await bank.initialize();
    exerciseRepository = ExerciseRepository(database);
    sessionRepository = SessionRepository(
      database,
      exerciseRepository: exerciseRepository,
    );
    controller = StatisticController(
      learningBankRepository: LearningBankRepository(database),
      appSettingRepository: AppSettingRepository(database),
      sessionRepository: sessionRepository,
      exerciseHistoryRepository: ExerciseHistoryRepository(database),
    );
  });

  tearDown(() => testDatabase.dispose());

  Future<WordExercise> createWordExercise() async {
    final exerciseId = await bank.addExercise('word');
    return await exerciseRepository.getById(exerciseId) as WordExercise;
  }

  Session createSession(WordExercise exercise) {
    return Session(
      exercises: [exercise],
      sessionType: SessionType.wordSession,
      config: SRSConfig(),
      bankId: bank.bankId,
      commitUid: bank.root,
    );
  }

  group('StatisticController', () {
    test('session statistics exclude unfinished sessions', () async {
      final exercise = await createWordExercise();
      final startedAt = DateTime.utc(2026, 9, 14, 10);

      final unfinished = createSession(exercise);
      unfinished.beginSession(startedAt);
      unfinished.intermediateResult.id = await sessionRepository.save(unfinished);

      final completed = createSession(exercise);
      completed.beginSession(startedAt.add(const Duration(hours: 1)));
      completed.intermediateResult.id = await sessionRepository.save(completed);
      completed.addTimeSpent(const Duration(minutes: 3));
      completed.endSession(startedAt.add(const Duration(hours: 1, minutes: 3)));
      await sessionRepository.completeSession(completed);

      final statistics = await controller.getSessionStatistics();

      expect(statistics.numberOfSessions, 1);
      expect(statistics.numberOfAnswers, 0);
      expect(statistics.averageNumberOfAnswersPerSession, 0);
      expect(statistics.totalTimeSpent, const Duration(minutes: 3));
    });

    test('completed sessions are grouped by their end date', () async {
      final dayStart = DateTime.utc(2026, 9, 15);
      final dayEnd = dayStart.add(const Duration(days: 1));

      final first = createSession(await createWordExercise());
      first.beginSession(dayStart.subtract(const Duration(minutes: 5)));
      first.intermediateResult.id = await sessionRepository.save(first);
      first.endSession(dayStart.add(const Duration(minutes: 5)));
      await sessionRepository.completeSession(first);

      final second = createSession(await createWordExercise());
      second.beginSession(dayEnd.subtract(const Duration(minutes: 5)));
      second.intermediateResult.id = await sessionRepository.save(second);
      second.endSession(dayEnd.add(const Duration(minutes: 5)));
      await sessionRepository.completeSession(second);

      final statistics = await controller.getSessionStatistics(
        startDate: dayStart,
        endDate: dayEnd,
      );

      expect(statistics.numberOfSessions, 1);
      expect(
        (await sessionRepository.getList(
          startedDate: dayStart,
          endDate: dayEnd,
          completedOnly: true,
        )).single.endAt?.toUtc(),
        dayStart.add(const Duration(minutes: 5)),
      );
    });

    test('session answer counters keep their answer semantics', () async {
      final exercise = await createWordExercise();
      final startedAt = DateTime.utc(2026, 9, 14, 10);
      final answeredAt = startedAt.add(const Duration(minutes: 1));
      final session = createSession(exercise);
      session.beginSession(startedAt);
      session.intermediateResult.id = await sessionRepository.save(session);
      final answeredExercise = session.currentExercise;

      session.submitAnswer(
        SubmittedExerciseAnswer(grade: Grade.easy, answeredAt: answeredAt),
      );
      session.addTimeSpent(const Duration(minutes: 1));
      session.endSession(answeredAt);
      await sessionRepository.saveAnswerProgress(session, answeredExercise);

      final statistics = await controller.getSessionStatistics();

      expect(statistics.numberOfAnswers, 1);
      expect(statistics.getNumberOfAnswersByStatus(ExerciseStatus.newExercise), 1);
      expect(statistics.numberOfExercisesCompleted, 1);
      expect(statistics.averageNumberOfAnswersPerSession, 1);
    });
  });
}
