import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/exercise/exercise.dart';

/// Immutable record of one submitted answer and its pre-answer exercise status.
class ExerciseHistoryEntry {
  final ExerciseHistoryId? id;
  final ExerciseProgressId exerciseId;

  final Grade grade;
  final DateTime answeredAt;

  /// Exercise status at the time the answer was submitted.
  final ExerciseStatus status;

  /// Identifies the answered sentence for sentence exercises.
  final int? sentenceInstanceId;
  final SentenceId? sentenceId;

  ExerciseHistoryEntry({
    this.id,
    required this.exerciseId,
    required this.grade,
    required this.answeredAt,
    required this.status,
    this.sentenceInstanceId,
    this.sentenceId,
  });

  factory ExerciseHistoryEntry.fromAnswer({
    required SubmittedExerciseAnswer answer,
    required ExerciseProgressId exerciseId,
    required ExerciseStatus status,
    int? sentenceInstanceId,
    SentenceId? sentenceId,
  }) {
    return ExerciseHistoryEntry(
      exerciseId: exerciseId,
      grade: answer.grade,
      answeredAt: answer.answeredAt,
      status: status,
      sentenceInstanceId: sentenceInstanceId,
      sentenceId: sentenceId,
    );
  }
}
