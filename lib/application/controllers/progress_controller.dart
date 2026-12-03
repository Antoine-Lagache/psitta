import 'dart:typed_data';

import 'package:psitta/infrastructure/persistence/repositories/progress_repository.dart';
import 'package:psitta/infrastructure/persistence/repositories/database_backup_repository.dart';

/// Coordinates destructive operations on learner progression.
class ProgressController {
  final ProgressRepository _repository;
  final DatabaseBackupRepository _backups;

  ProgressController(this._repository, this._backups);

  int get currentSchemaVersion => _backups.schemaVersion;

  Future<void> resetAllProgress() => _repository.resetAllProgress();

  Future<Uint8List> createDatabaseBackup() => _backups.createDatabaseBackup();

  Future<int> inspectDatabaseBackup(Uint8List bytes) =>
      _backups.inspectDatabaseBackup(bytes);

  /// Older backups are migrated, including their learning content, before
  /// the active database is replaced.
  Future<void> restoreDatabaseBackup(Uint8List bytes, {required bool allowMigration}) =>
      _backups.restoreDatabaseBackup(bytes, allowMigration: allowMigration);
}
