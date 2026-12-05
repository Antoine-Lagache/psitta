import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/exercise/exercise.dart';

/// Immutable record of one submitted answer and its pre-answer exercise status.
class ExerciseHistoryEntry {
  /// Null until the answer event has been inserted into the local database.
  final ExerciseHistoryId? id;
  final ExerciseProgressId exerciseId;

  final Grade grade;
  final DateTime answeredAt;

  /// Exercise status at the time the answer was submitted.
  final ExerciseStatus status;

  /// Exact sentence presented; null for non-sentence exercises.
  final SentenceId? sentenceId;

  ExerciseHistoryEntry({
    this.id,
    required this.exerciseId,
    required this.grade,
    required this.answeredAt,
    required this.status,
    this.sentenceId,
  });

  factory ExerciseHistoryEntry.fromAnswer({
    required SubmittedExerciseAnswer answer,
    required ExerciseProgressId exerciseId,
    required ExerciseStatus status,
    SentenceId? sentenceId,
  }) {
    return ExerciseHistoryEntry(
      exerciseId: exerciseId,
      grade: answer.grade,
      answeredAt: answer.answeredAt,
      status: status,
      sentenceId: sentenceId,
    );
  }
}
