import 'package:sqlite_async/sqlite_async.dart' as sqlite;

/// Low-level SQLite snapshot operations. The repository owns file handling,
/// schema compatibility, migration, dependency ordering, and transactions.
final class DatabaseSnapshotDao {
  Future<void> vacuumInto(sqlite.SqliteWriteContext tx, String path) async {
    await tx.execute('VACUUM INTO ?', [path]);
  }

  Future<int> getUserVersion(sqlite.SqliteReadContext tx) async {
    final row = await tx.get('PRAGMA user_version');
    return row['user_version'] as int;
  }

  Future<bool> isIntegrityValid(sqlite.SqliteReadContext tx) async {
    final row = await tx.get('PRAGMA integrity_check');
    return row['integrity_check'] == 'ok';
  }

  Future<bool> areForeignKeysValid(sqlite.SqliteReadContext tx) async =>
      (await tx.getAll('PRAGMA foreign_key_check')).isEmpty;

  Future<Map<String, Set<String>>> getTableDependencies(
    sqlite.SqliteReadContext tx,
  ) async {
    final tables = await tx.getAll(
      "SELECT name FROM sqlite_master WHERE type = 'table' "
      "AND name NOT LIKE 'sqlite_%' ORDER BY name",
    );
    final pending = <String, Set<String>>{};
    for (final table in tables) {
      final name = table['name'] as String;
      final keys = await tx.getAll('PRAGMA foreign_key_list(${_quoteIdentifier(name)})');
      pending[name] = keys
          .map((key) => key['table'] as String)
          .where((parent) => parent != name)
          .toSet();
    }
    return pending;
  }

  Future<Map<String, List<String>>> getSchema(sqlite.SqliteReadContext tx) async {
    final objects = await tx.getAll(
      "SELECT type, name, sql FROM sqlite_master WHERE sql IS NOT NULL "
      "AND name NOT LIKE 'sqlite_%' ORDER BY type, name",
    );
    return {
      for (final object in objects)
        '${object['type']}:${object['name']}': [object['sql'] as String],
    };
  }

  Future<List<Map<String, dynamic>>> getRows(sqlite.SqliteReadContext tx, String table) =>
      tx.getAll('SELECT * FROM ${_quoteIdentifier(table)}');

  /// Tables must be ordered parent-first by the caller.
  Future<void> replaceRows(
    sqlite.SqliteWriteContext tx,
    Map<String, List<Map<String, dynamic>>> rows,
  ) async {
    // Commit references can refer to rows inserted later in this snapshot.
    await tx.execute('PRAGMA defer_foreign_keys = ON');
    for (final table in rows.keys.toList().reversed) {
      await tx.execute('DELETE FROM ${_quoteIdentifier(table)}');
    }
    for (final entry in rows.entries) {
      if (entry.value.isEmpty) continue;
      // Rows of one table share their columns: insert them in one batch, as a
      // round trip to the SQLite isolate per row is far slower.
      final names = entry.value.first.keys.toList();
      final columns = names.map(_quoteIdentifier).join(', ');
      final placeholders = List.filled(names.length, '?').join(', ');
      await tx.executeBatch(
        'INSERT INTO ${_quoteIdentifier(entry.key)} ($columns) VALUES ($placeholders)',
        [
          for (final row in entry.value) [for (final name in names) row[name]],
        ],
      );
    }
    if (!await areForeignKeysValid(tx)) {
      throw const FormatException('The backup contains invalid references.');
    }
  }

  String _quoteIdentifier(String identifier) => '"${identifier.replaceAll('"', '""')}"';
}
