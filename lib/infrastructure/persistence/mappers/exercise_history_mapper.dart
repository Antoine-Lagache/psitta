import 'package:psitta/domain/history/exercise_history_entry.dart';
import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/exercise/exercise_status.dart';
import 'package:psitta/domain/srs/grade.dart';
import 'package:psitta/utils/conversion/time_conversion.dart';

/// Maps SQL rows directly to domain history entries.
class ExerciseHistoryMapper {
  const ExerciseHistoryMapper();

  static ExerciseHistoryEntry toDomain(Map<String, Object?> row) {
    final uid = row['sentence_commit_uid'] as String?;
    final change = row['sentence_change_id'] as int?;
    if ((uid == null) != (change == null)) {
      throw StateError('Incomplete sentence reference in history');
    }
    final id = row['id'] as int?;
    return ExerciseHistoryEntry(
      id: id == null ? null : ExerciseHistoryId(id),
      exerciseId: ExerciseProgressId(row['exercise_progress_id'] as int),
      sentenceId: uid == null ? null : SentenceId((CommitUid(uid), change!)),
      grade: Grade.fromInt(row['grade'] as int),
      answeredAt: safeParseDate(row['answered_at'] as String)!,
      status: ExerciseStatus.fromCode(row['status'] as int),
    );
  }

  static Map<String, Object?> toPersistence(ExerciseHistoryEntry entry) => {
    'id': entry.id?.value,
    'exercise_progress_id': entry.exerciseId.value,
    'sentence_commit_uid': entry.sentenceId?.commitUid.value,
    'sentence_change_id': entry.sentenceId?.changeId,
    'grade': entry.grade.toInt(),
    'answered_at': toIsoUtc(entry.answeredAt),
    'status': entry.status.code,
  };
}
