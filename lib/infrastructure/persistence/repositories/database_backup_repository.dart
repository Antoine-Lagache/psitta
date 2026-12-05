import 'package:psitta/infrastructure/persistence/dao/database_snapshot_dao.dart';
import 'dart:io';
import 'dart:typed_data';

import 'package:psitta/infrastructure/persistence/database/migration_runner.dart';
import 'package:psitta/infrastructure/persistence/database/psitta_sqlite_open_factory.dart';
import 'package:sqlite_async/sqlite_async.dart' as sqlite;

/// Validates and restores SQLite snapshots without disabling foreign keys.
class DatabaseBackupRepository {
  final sqlite.SqliteDatabase database;
  final MigrationRunner migrationRunner;

  /// Brings a migrated backup's content up to date, such as installing the
  /// current bank and attaching 0.1/0.2 progress, before it is compared with
  /// the active database.
  final Future<void> Function(sqlite.SqliteDatabase backup)? prepareContent;
  final _snapshots = DatabaseSnapshotDao();

  DatabaseBackupRepository(
    this.database, {
    required this.migrationRunner,
    this.prepareContent,
  });

  int get schemaVersion => migrationRunner.latestVersion;

  /// Returns a consistent SQLite snapshot, including content and settings.
  Future<Uint8List> createDatabaseBackup() async {
    final snapshot = File(
      '${Directory.systemTemp.path}/psitta-backup-${DateTime.now().microsecondsSinceEpoch}.db',
    );
    try {
      await database.writeLock((tx) => _snapshots.vacuumInto(tx, snapshot.path));
      return await snapshot.readAsBytes();
    } finally {
      if (await snapshot.exists()) await snapshot.delete();
    }
  }

  /// Inspects the file before confirmation; migration runs only during restoration.
  /// Returns its original schema version for the confirmation shown in Settings.
  Future<int> inspectDatabaseBackup(Uint8List bytes) {
    return _withTemporaryBackup(bytes, (path) async {
      sqlite.SqliteDatabase? backup;
      try {
        backup = await _openBackupDatabase(path);
        final originalVersion = await _readAndValidateVersion(backup);
        if (originalVersion == schemaVersion) {
          await _validateCompatibleSchema(backup);
        }
        return originalVersion;
      } on UnsupportedError {
        rethrow;
      } on FormatException {
        rethrow;
      } on Object catch (error) {
        throw FormatException('This is not a valid Psitta database backup: $error');
      } finally {
        if (backup != null) await backup.close();
      }
    });
  }

  /// Prepares the source completely before replacing the destination atomically.
  Future<void> restoreDatabaseBackup(Uint8List bytes, {required bool allowMigration}) {
    return _withTemporaryBackup(bytes, (path) async {
      final backup = await _openBackupDatabase(path);
      try {
        final version = await _readAndValidateVersion(backup);
        if (version < schemaVersion && !allowMigration) {
          throw StateError('Migration of this older backup was not confirmed.');
        }
        await _prepareBackupDatabase(backup, version);
        await _validateCompatibleSchema(backup);
        // Materialize the validated snapshot before touching the active database.
        final rows = await backup.readTransaction((tx) async {
          final dependencies = await _snapshots.getTableDependencies(tx);
          final order = _dependencyOrder(dependencies);
          return {for (final table in order) table: await _snapshots.getRows(tx, table)};
        });
        await database.writeTransaction((tx) => _snapshots.replaceRows(tx, rows));
      } finally {
        await backup.close();
      }
    });
  }

  /// Parent tables precede children; self-references are deferred on restore.
  List<String> _dependencyOrder(Map<String, Set<String>> pending) {
    final ordered = <String>[];
    while (pending.isNotEmpty) {
      final ready = pending.keys.where((name) => pending[name]!.isEmpty).toList();
      if (ready.isEmpty) {
        throw const FormatException(
          'Restoring this cyclic database schema is unsupported.',
        );
      }
      ordered.addAll(ready);
      for (final name in ready) {
        pending.remove(name);
      }
      for (final parents in pending.values) {
        parents.removeAll(ready);
      }
    }
    return ordered;
  }

  Future<int> _readAndValidateVersion(sqlite.SqliteDatabase backup) async {
    if (!await backup.readTransaction(_snapshots.isIntegrityValid)) {
      throw const FormatException('The selected SQLite database is corrupted.');
    }

    final version = await backup.readTransaction(_snapshots.getUserVersion);
    if (version > schemaVersion) {
      throw UnsupportedError(
        'This backup comes from a newer Psitta database version ($version). '
        'This app supports version $schemaVersion.',
      );
    }
    if (version < 1) {
      throw FormatException('Database version $version is not a valid Psitta backup.');
    }
    return version;
  }

  Future<void> _prepareBackupDatabase(
    sqlite.SqliteDatabase backup,
    int originalVersion,
  ) async {
    if (originalVersion < schemaVersion) {
      await migrationRunner.migrate(backup);
    }
    await prepareContent?.call(backup);
    final migratedVersion = await backup.readTransaction(_snapshots.getUserVersion);
    if (migratedVersion != schemaVersion) {
      throw FormatException(
        'The backup could not be migrated to database version $schemaVersion.',
      );
    }
    if (!await backup.readTransaction(_snapshots.areForeignKeysValid)) {
      throw const FormatException('The backup contains invalid database references.');
    }
  }

  Future<void> _validateCompatibleSchema(sqlite.SqliteDatabase backup) async {
    final currentSchema = await database.readTransaction(_snapshots.getSchema);
    final backupSchema = await backup.readTransaction(_snapshots.getSchema);
    if (currentSchema.length != backupSchema.length ||
        currentSchema.keys.toSet().difference(backupSchema.keys.toSet()).isNotEmpty ||
        backupSchema.keys.toSet().difference(currentSchema.keys.toSet()).isNotEmpty) {
      throw const FormatException(
        'The database structure does not match a Psitta backup.',
      );
    }
    for (final table in currentSchema.keys) {
      if (!_sameList(currentSchema[table]!, backupSchema[table]!)) {
        throw FormatException('The backup has an incompatible "$table" table.');
      }
    }
  }

  bool _sameList(List<String> left, List<String> right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (left[index] != right[index]) return false;
    }
    return true;
  }

  Future<sqlite.SqliteDatabase> _openBackupDatabase(String path) async {
    final backup = sqlite.SqliteDatabase.withFactory(PsittaSqliteOpenFactory(path: path));
    try {
      await backup.initialize();
      return backup;
    } on Object {
      await backup.close();
      rethrow;
    }
  }

  Future<T> _withTemporaryBackup<T>(
    Uint8List bytes,
    Future<T> Function(String path) action,
  ) async {
    final directory = await Directory.systemTemp.createTemp('psitta_backup_');
    try {
      final file = File('${directory.path}/backup.db');
      await file.writeAsBytes(bytes, flush: true);
      return await action(file.path);
    } finally {
      await directory.delete(recursive: true);
    }
  }
}
