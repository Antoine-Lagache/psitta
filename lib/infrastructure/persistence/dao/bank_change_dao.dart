import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/learning_bank/bank_change.dart';
import 'package:psitta/infrastructure/persistence/mappers/bank_change_mapper.dart';
import 'package:sqlite_async/sqlite_async.dart' as sqlite;

/// Stores change snapshots without resolving their editorial history.
final class BankChangeDao {
  Future<BankChange?> getById(
    sqlite.SqliteReadContext database,
    BankChangeRef ref,
  ) async {
    final rows = await database.getAll(
      'SELECT * FROM bank_change WHERE commit_uid = ? AND change_id = ?',
      [ref.commitUid.value, ref.changeId],
    );
    return rows.isEmpty ? null : BankChangeMapper.toDomain(rows.single);
  }

  Future<List<BankChange>> getByCommit(
    sqlite.SqliteReadContext database,
    CommitUid uid,
  ) async {
    final rows = await database.getAll(
      'SELECT * FROM bank_change WHERE commit_uid = ? ORDER BY change_id',
      [uid.value],
    );
    return rows.map(BankChangeMapper.toDomain).toList(growable: false);
  }

  Future<void> delete(sqlite.SqliteWriteContext transaction, BankChangeRef ref) async {
    await transaction.execute(
      'DELETE FROM bank_change WHERE commit_uid = ? AND change_id = ?',
      [ref.commitUid.value, ref.changeId],
    );
  }

  Future<void> insertAll(
    sqlite.SqliteWriteContext transaction,
    Iterable<BankChange> changes,
  ) async {
    final rows = [
      for (final row in changes.map(BankChangeMapper.toPersistence))
        [
          row['commit_uid'],
          row['change_id'],
          row['previous_commit_uid'],
          row['previous_change_id'],
          row['change_type'],
          row['payload_json'],
        ],
    ];
    if (rows.isEmpty) return;
    // One batch: a round trip to the SQLite isolate per row is far slower.
    await transaction.executeBatch('''
      INSERT INTO bank_change (
        commit_uid,
        change_id,
        previous_commit_uid,
        previous_change_id,
        change_type,
        payload_json
      ) VALUES (?, ?, ?, ?, ?, ?)
      ''', rows);
  }
}
