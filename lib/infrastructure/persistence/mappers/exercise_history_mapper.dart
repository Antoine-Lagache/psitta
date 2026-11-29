import 'package:psitta/infrastructure/persistence/dao/bank_exercise_history_dao.dart';
import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/exercise/exercise_status.dart';
import 'package:psitta/domain/history/exercise_history_entry.dart';
import 'package:psitta/domain/srs/grade.dart';
import 'package:psitta/infrastructure/persistence/models/exercise_history/exercise_history_persistence.dart';
import 'package:psitta/utils/conversion/time_conversion.dart';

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
    if (entry.sentenceInstanceId != null && entry.sentenceId == null) {
      throw ArgumentError('Missing exact editorial sentence reference');
    }
    return (
      id: entry.id,
      exerciseId: entry.exerciseId,
      grade: entry.grade,
      answeredAt: entry.answeredAt,
      status: entry.status,
      sentenceId: entry.sentenceId,
    );
  }

  static ExerciseHistoryPersistence toPersistence(ExerciseHistoryEntry domain) {
    return ExerciseHistoryPersistence(
      id: domain.id?.value,
      exerciseId: domain.exerciseId.value,
      sentenceInstanceId: domain.sentenceInstanceId,
      grade: domain.grade.toInt(),
      answeredAt: toIsoUtc(domain.answeredAt)!,
      status: domain.status.code,
    );
  }

  static ExerciseHistoryEntry toDomain(ExerciseHistoryPersistence persistence) {
    return ExerciseHistoryEntry(
      id: persistence.id == null ? null : ExerciseHistoryId(persistence.id!),
      exerciseId: ExerciseProgressId(persistence.exerciseId),
      grade: Grade.fromInt(persistence.grade),
      answeredAt: safeParseDate(persistence.answeredAt)!,
      status: ExerciseStatus.fromCode(persistence.status),
      sentenceInstanceId: persistence.sentenceInstanceId,
    );
  }
}
