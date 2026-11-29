import 'package:psitta/domain/history/exercise_history_entry.dart';
import 'package:psitta/infrastructure/persistence/mappers/exercise_history_mapper.dart';
import 'package:psitta/domain/identity/entity_id.dart';
import 'package:sqlite_async/sqlite_async.dart' as sqlite;

/// Persists answer events with exact editorial sentence references.
final class BankExerciseHistoryDao {
  Future<List<ExerciseHistoryEntry>> getList(
    sqlite.SqliteReadContext database, {
    ExerciseProgressId? exerciseId,
    String? startDate,
    String? endDate,
  }) async {
    final conditions = ['exercise_progress_id IS NOT NULL'];
    final parameters = <Object?>[];
    if (exerciseId != null) {
      conditions.add('exercise_progress_id = ?');
      parameters.add(exerciseId.value);
    }
    if (startDate != null) {
      conditions.add('answered_at >= ?');
      parameters.add(startDate);
    }
    if (endDate != null) {
      conditions.add('answered_at < ?');
      parameters.add(endDate);
    }
    final rows = await database.getAll('''
      SELECT * FROM exercise_history WHERE ${conditions.join(' AND ')}
      ORDER BY answered_at DESC, id DESC
      ''', parameters);
    return rows.map(ExerciseHistoryMapper.toDomain).toList(growable: false);
  }

  Future<ExerciseHistoryEntry?> getById(
    sqlite.SqliteReadContext database,
    ExerciseHistoryId id,
  ) async {
    final rows = await database.getAll(
      'SELECT * FROM exercise_history WHERE id = ? AND exercise_progress_id IS NOT NULL',
      [id.value],
    );
    return rows.isEmpty ? null : ExerciseHistoryMapper.toDomain(rows.single);
  }

  Future<ExerciseHistoryId> insert(
    sqlite.SqliteWriteContext transaction,
    ExerciseHistoryEntry entry,
  ) async {
    if (entry.id != null) throw ArgumentError('History already has an ID');
    final row = ExerciseHistoryMapper.toPersistence(entry);
    final rows = await transaction.execute(
      '''
      INSERT INTO exercise_history (
        exercise_progress_id, sentence_commit_uid, sentence_change_id,
        grade, answered_at, status
      ) VALUES (?, ?, ?, ?, ?, ?) RETURNING id
      ''',
      [
        row['exercise_progress_id'],
        row['sentence_commit_uid'],
        row['sentence_change_id'],
        row['grade'],
        row['answered_at'],
        row['status'],
      ],
    );
    return ExerciseHistoryId(rows.single['id'] as int);
  }

  Future<void> insertAll(
    sqlite.SqliteWriteContext transaction,
    List<ExerciseHistoryEntry> history,
  ) async {
    for (final entry in history) {
      await insert(transaction, entry);
    }
  }

  Future<bool> hasHistory(
    sqlite.SqliteReadContext database,
    ExerciseProgressId id,
  ) async {
    final rows = await database.getAll(
      'SELECT 1 FROM exercise_history WHERE exercise_progress_id = ? LIMIT 1',
      [id.value],
    );
    return rows.isNotEmpty;
  }

  Future<void> delete(sqlite.SqliteWriteContext transaction, ExerciseHistoryId id) async {
    await transaction.execute('DELETE FROM exercise_history WHERE id = ?', [id.value]);
  }

  Future<void> deleteAll(
    sqlite.SqliteWriteContext transaction,
    ExerciseProgressId id,
  ) async {
    await transaction.execute(
      'DELETE FROM exercise_history WHERE exercise_progress_id = ?',
      [id.value],
    );
  }

  Future<void> deleteAllEntries(sqlite.SqliteWriteContext tx) async {
    await tx.execute('DELETE FROM exercise_history');
  }
}
