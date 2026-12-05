import 'dart:io';

import 'package:psitta/infrastructure/persistence/database/migration_registry.dart';
import 'package:psitta/infrastructure/persistence/database/psitta_sqlite_open_factory.dart';
import 'package:sqlite_async/sqlite_async.dart' as sqlite;

/// Owns an isolated, file-backed SQLite database for one persistence test.
final class PersistenceTestDatabase {
  final Directory directory;
  final String path;
  sqlite.SqliteDatabase database;

  PersistenceTestDatabase._({
    required this.directory,
    required this.path,
    required this.database,
  });

  static Future<PersistenceTestDatabase> create({bool migrate = true}) async {
    final directory = await Directory.systemTemp.createTemp('psitta_test_');
    final path = '${directory.path}/test.db';
    final database = sqlite.SqliteDatabase.withFactory(
      PsittaSqliteOpenFactory(path: path),
    );

    try {
      await database.initialize();
      if (migrate) {
        await createMigrationRunner().migrate(database);
      }
      return PersistenceTestDatabase._(
        directory: directory,
        path: path,
        database: database,
      );
    } on Object {
      await database.close();
      await directory.delete(recursive: true);
      rethrow;
    }
  }

  /// Creates a database using only the v0.3 target schema.
  static Future<PersistenceTestDatabase> createTarget() async {
    final db = await create(migrate: false);
    try {
      final schema = await File(
        'docs/architecture/database_schema_v0.3.sql',
      ).readAsString();
      await db.database.writeTransaction((tx) async {
        for (final statement in schema.split(';')) {
          if (statement.trim().isNotEmpty) await tx.execute(statement);
        }
      });
      return db;
    } on Object {
      await db.dispose();
      rethrow;
    }
  }

  /// Reopens the same database file to exercise persisted state and setup.
  Future<void> reopen({bool migrate = true}) async {
    await database.close();

    final reopened = sqlite.SqliteDatabase.withFactory(
      PsittaSqliteOpenFactory(path: path),
    );

    try {
      await reopened.initialize();
      if (migrate) {
        await createMigrationRunner().migrate(reopened);
      }
      database = reopened;
    } on Object {
      await reopened.close();
      rethrow;
    }
  }

  /// Inserts a local media catalog row, a table without bank dependencies.
  Future<int> insertMedia() {
    return database.writeTransaction((transaction) async {
      final count =
          (await transaction.get('SELECT COUNT(*) AS n FROM media'))['n'] as int;
      final result = await transaction.execute(
        '''
        INSERT INTO media (path, mime_type, size, sha256)
        VALUES (?, 'audio/ogg', 1, ?) RETURNING id
        ''',
        ['file:///media-$count.ogg', (count + 1).toRadixString(16).padLeft(64, '0')],
      );
      return result.first['id'] as int;
    });
  }

  Future<int> countRows(String table) {
    return database.readTransaction((transaction) async {
      final rows = await transaction.getAll('SELECT COUNT(*) AS count FROM $table');
      return rows.single['count'] as int;
    });
  }

  Future<void> dispose() async {
    await database.close();
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  }
}
