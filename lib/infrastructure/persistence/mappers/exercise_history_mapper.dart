import 'package:psitta/infrastructure/persistence/dao/bank_exercise_history_dao.dart';
import 'package:psitta/domain/history/exercise_history_entry.dart';

/// Translates answer-history entries to and from database-safe values.
class ExerciseHistoryMapper {
  const ExerciseHistoryMapper();

  static ExerciseHistoryEntry fromBankHistory(BankHistoryEntry entry) {
    return ExerciseHistoryEntry(
      id: entry.id,
      exerciseId: entry.exerciseId,
      grade: entry.grade,
      answeredAt: entry.answeredAt,
      status: entry.status,
      sentenceId: entry.sentenceId,
    );
  }

  static BankHistoryEntry toBankHistory(ExerciseHistoryEntry entry) {
    return (
      id: entry.id,
      exerciseId: entry.exerciseId,
      grade: entry.grade,
      answeredAt: entry.answeredAt,
      status: entry.status,
      sentenceId: entry.sentenceId,
    );
  }

}
