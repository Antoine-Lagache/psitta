import 'package:sqlite_async/sqlite_async.dart' as sqlite;

import 'release_content_migration.dart';

/// Installs missing bundled content after a database restoration.
class ReleasedContentInstaller {
  final sqlite.SqliteDatabase database;

  ReleasedContentInstaller(this.database);

  Future<void> installMissing() async {
    await ReleaseContentMigration(database).migrateIfNeeded();
  }
}
