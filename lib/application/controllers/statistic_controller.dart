import 'package:psitta/infrastructure/persistence/repositories/learning_bank_repository.dart';
import 'package:psitta/application/models/statistics/exercise_statistics.dart';
import 'package:psitta/application/models/statistics/session_statistics.dart';
import 'package:psitta/application/models/statistics/exercise_progress_counts.dart';
import 'package:psitta/application/controllers/daily_streak_controller.dart';
import 'package:psitta/domain/history/exercise_history_entry.dart';
import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/sessions/session_result.dart';
import 'package:psitta/domain/sessions/session_type.dart';
import 'package:psitta/domain/srs/grade.dart';
import 'package:psitta/infrastructure/persistence/repositories/app_setting_repository.dart';

import 'package:psitta/infrastructure/persistence/repositories/exercise_history_repository.dart';
import 'package:psitta/infrastructure/persistence/repositories/session_repository.dart';
import 'package:psitta/infrastructure/persistence/repositories/exercise_repository.dart';

/// Builds application statistics from persisted sessions and answer history.
class StatisticController {
  final LearningBankRepository _learningBankRepository;
  final AppSettingRepository _appSettingRepository;
  final SessionRepository _sessionRepository;
  final ExerciseHistoryRepository _exerciseHistoryRepository;
  final ExerciseRepository? _exerciseRepository;
  final DailyStreakController? _dailyStreakController;

  StatisticController({
    required LearningBankRepository learningBankRepository,
    required AppSettingRepository appSettingRepository,
    required SessionRepository sessionRepository,
    required ExerciseHistoryRepository exerciseHistoryRepository,
    ExerciseRepository? exerciseRepository,
    DailyStreakController? dailyStreakController,
  }) : _learningBankRepository = learningBankRepository,
       _appSettingRepository = appSettingRepository,
       _sessionRepository = sessionRepository,
       _exerciseHistoryRepository = exerciseHistoryRepository,
       _exerciseRepository = exerciseRepository,
       _dailyStreakController = dailyStreakController;

  Future<ExerciseProgressCounts> getExerciseProgressCounts() async {
    final bank = await _learningBankRepository.requireSingleBank();
    final byType = await _exerciseRepository?.countProgressByType(bank.id) ?? const {};
    var notStarted = 0;
    var started = 0;
    var mastered = 0;
    for (final counts in byType.values) {
      notStarted += counts.notStarted;
      started += counts.started;
      mastered += counts.mastered;
    }
    return ExerciseProgressCounts(
      notStarted: notStarted,
      started: started,
      mastered: mastered,
      byType: byType,
    );
  }

  /// UTC bounds of the current learning day, which starts at the configured
  /// day start rather than at midnight.
  Future<({DateTime start, DateTime end})> getTodayRange([DateTime? now]) async {
    final dayStart = await _appSettingRepository.getDayStart();
    final range = dayStart.rangeOf((now ?? DateTime.now()).toLocal());
    return (start: range.start.toUtc(), end: range.end.toUtc());
  }

  Future<int> getDailyStreak() => _dailyStreakController?.getCurrent() ?? Future.value(0);

  Future<({int count, bool activityToday})> getDailyStreakStatus() =>
      _dailyStreakController?.getStatus() ??
      Future.value((count: 0, activityToday: false));

  /// Aggregates session statistics over the half-open requested date range.
  Future<SessionStatistics> getSessionStatistics({
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final sessions = await _sessionRepository.getList(
      startedDate: startDate,
      endDate: endDate,
      completedOnly: true,
    );

    return _calculateSessionStatistics(sessions);
  }

  /// Aggregates answer statistics over the half-open requested date range.
  Future<ExerciseStatistics> getExerciseStatistics({
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final history = await _exerciseHistoryRepository.getList(
      startDate: startDate,
      endDate: endDate,
    );

    return _calculateExerciseStatistics(history);
  }

  SessionStatistics _calculateSessionStatistics(List<SessionResult> sessions) {
    int numberOfAnswers = 0;
    int numberOfExercisesCompleted = 0;

    final numberOfSessionsBySessionType = List<int>.filled(SessionType.values.length, 0);

    final numberOfAnswersByStatus = List<int>.filled(ExerciseStatus.values.length, 0);

    Duration totalTimeSpent = Duration.zero;
    for (final session in sessions) {
      numberOfSessionsBySessionType[session.sessionType.index]++;

      for (final status in ExerciseStatus.values) {
        final count = session.getNumberOfAnswersByStatus(status);

        numberOfAnswersByStatus[status.index] += count;
        numberOfAnswers += count;
      }

      numberOfExercisesCompleted += session.numberOfUniqueExercisesCompleted;

      totalTimeSpent += session.totalTimeSpent;
    }

    return SessionStatistics(
      numberOfSessions: sessions.length,
      numberOfSessionsBySessionType: numberOfSessionsBySessionType,
      numberOfAnswers: numberOfAnswers,
      numberOfExercisesCompleted: numberOfExercisesCompleted,
      numberOfAnswersByStatus: numberOfAnswersByStatus,
      totalTimeSpent: totalTimeSpent,
      numberOfTimedSessions: sessions.length,
      averageTimePerSession: sessions.isEmpty
          ? Duration.zero
          : totalTimeSpent ~/ sessions.length,
      averageNumberOfAnswersPerSession: sessions.isEmpty
          ? 0.0
          : numberOfAnswers / sessions.length,
    );
  }

  ExerciseStatistics _calculateExerciseStatistics(List<ExerciseHistoryEntry> history) {
    final numberOfAnswersByGrade = List<int>.filled(Grade.values.length, 0);
    final numberOfAnswersByStatus = List<int>.filled(ExerciseStatus.values.length, 0);

    final exerciseIds = <ExerciseProgressId>{};

    for (final entry in history) {
      numberOfAnswersByGrade[entry.grade.toInt() - 1]++;
      numberOfAnswersByStatus[entry.status.index]++;
      exerciseIds.add(entry.exerciseId);
    }

    return ExerciseStatistics(
      totalNumberAnswers: history.length,
      numberOfAnswersByGrade: numberOfAnswersByGrade,
      numberOfAnswersByStatus: numberOfAnswersByStatus,
      numberOfDistinctExercisesAnswered: exerciseIds.length,
    );
  }
}
