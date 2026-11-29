import 'package:sqlite_async/sqlite_async.dart' as sqlite;

/// Local application preferences and streak state.
final class AppSettingDao {
  Future<String?> get(sqlite.SqliteReadContext tx, String key) async {
    final rows = await tx.getAll('SELECT value FROM app_setting WHERE key = ?', [
      key,
    ]);
    return rows.isEmpty ? null : rows.single['value'] as String;
  }

  Future<void> set(sqlite.SqliteWriteContext tx, String key, String value) async {
    await tx.execute(
      'INSERT INTO app_setting (key, value) VALUES (?, ?) '
      'ON CONFLICT(key) DO UPDATE SET value = excluded.value',
      [key, value],
    );
  }

  Future<void> setAll(sqlite.SqliteWriteContext tx, Map<String, String> values) async {
    for (final entry in values.entries) {
      await set(tx, entry.key, entry.value);
    }
  }

  Future<void> resetStreak(sqlite.SqliteWriteContext tx) async {
    await tx.execute(
      "DELETE FROM app_setting WHERE key LIKE 'statistics.daily_streak.%'",
    );
  }
}
