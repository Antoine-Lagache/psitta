import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/exercise/exercise_status.dart';
import 'package:psitta/domain/sessions/session_type.dart';

export 'package:psitta/domain/exercise/exercise_status.dart';

/// Mutable aggregate owned by [Session] and persisted as the session result.
class SessionResult {
  /// Null until the new session is persisted.
  SessionResultId? id;

  /// Local bank and exact editorial state captured when the session starts.
  /// Both are nullable only until legacy session persistence is removed.
  final LearningBankId? bankId;
  final CommitUid? commitUid;

  SessionType sessionType;

  List<int> numberOfAnswersByStatus;
  int getNumberOfAnswersByStatus(ExerciseStatus status) {
    return numberOfAnswersByStatus[status.index];
  }

  int numberOfUniqueExercisesCompleted;

  DateTime? startedAt;
  DateTime? endAt;
  Duration totalTimeSpent;

  SessionResult({
    this.id,
    this.bankId,
    this.commitUid,
    required this.sessionType,
    this.totalTimeSpent = Duration.zero,
  }) : numberOfAnswersByStatus = List<int>.filled(ExerciseStatus.values.length, 0),
       numberOfUniqueExercisesCompleted = 0,
       endAt = null {
    if ((bankId == null) != (commitUid == null)) {
      throw ArgumentError('Session bank context must be complete');
    }
    if (totalTimeSpent.isNegative) {
      throw ArgumentError.value(totalTimeSpent, 'totalTimeSpent', 'Must not be negative');
    }
  }
}
