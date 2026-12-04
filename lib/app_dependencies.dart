import 'package:psitta/infrastructure/persistence/repositories/learning_bank_repository.dart';
import 'package:psitta/application/controllers/content_controller.dart';
import 'package:psitta/application/controllers/daily_streak_controller.dart';
import 'package:psitta/application/controllers/progress_controller.dart';
import 'package:psitta/application/controllers/session_controller.dart';
import 'package:psitta/application/controllers/settings_controller.dart';
import 'package:psitta/application/controllers/statistic_controller.dart';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:psitta/infrastructure/media/media_store.dart';
import 'package:psitta/infrastructure/persistence/database/sqlite_database.dart';
import 'package:psitta/infrastructure/persistence/repositories/app_setting_repository.dart';
import 'package:psitta/infrastructure/persistence/repositories/session_profile_repository.dart';
import 'package:psitta/infrastructure/persistence/release/release_content_migration.dart';
import 'package:psitta/infrastructure/persistence/repositories/content_repository.dart';
import 'package:psitta/infrastructure/persistence/repositories/exercise_history_repository.dart';
import 'package:psitta/infrastructure/persistence/repositories/exercise_repository.dart';
import 'package:psitta/infrastructure/persistence/repositories/media_repository.dart';
import 'package:psitta/infrastructure/persistence/repositories/progress_repository.dart';
import 'package:psitta/infrastructure/persistence/repositories/database_backup_repository.dart';
import 'package:psitta/infrastructure/persistence/repositories/session_repository.dart';
import 'package:psitta/ui/presentation/content/content_renderer.dart';
import 'package:psitta/ui/presentation/content/field_renderer.dart';
import 'package:psitta/ui/presentation/content/media_resolver.dart';

/// Creates and owns the long-lived dependencies shared by the application.
class AppDependencies {
  final SqliteDatabase _database;

  late final ContentController contentController;
  late final SessionController sessionController;
  late final StatisticController statisticController;
  late final SettingsController settingsController;
  late final ProgressController progressController;
  late final ContentRenderer contentRenderer;

  AppDependencies._(this._database, MediaStore mediaStore) {
    final connection = _database.database;
    final contentRepository = ContentRepository(connection);
    final exerciseRepository = ExerciseRepository(connection);
    final learningBankRepository = LearningBankRepository(connection);
    final sessionRepository = SessionRepository(
      connection,
      exerciseRepository: exerciseRepository,
    );
    final appSettingRepository = AppSettingRepository(connection);
    final dailyStreakController = DailyStreakController(appSettingRepository);
    final profileRepository = SessionProfileRepository(connection);
    settingsController = SettingsController(appSettingRepository, profileRepository);
    progressController = ProgressController(
      ProgressRepository(connection),
      DatabaseBackupRepository(
        connection,
        migrationRunner: _database.migrationRunner,
        prepareContent: (backup) => ReleaseContentMigration(backup).migrateIfNeeded(),
      ),
    );

    contentController = ContentController(
      contentRepository: contentRepository,
      mediaRepository: MediaRepository(connection),
      mediaStore: mediaStore,
    );
    sessionController = SessionController(
      learningBankRepository: learningBankRepository,
      sessionRepository: sessionRepository,
      exerciseRepository: exerciseRepository,
      contentController: contentController,
      dailyStreakController: dailyStreakController,
      profileRepository: profileRepository,
      appSettingRepository: appSettingRepository,
    );
    statisticController = StatisticController(
      learningBankRepository: learningBankRepository,
      appSettingRepository: appSettingRepository,
      sessionRepository: sessionRepository,
      exerciseHistoryRepository: ExerciseHistoryRepository(connection),
      exerciseRepository: exerciseRepository,
      dailyStreakController: dailyStreakController,
    );
    contentRenderer = ContentRenderer(FieldRenderer(MediaResolver(contentController)));
  }

  /// [onContentUpdate] is called before the release content migration runs,
  /// which takes a few seconds after an upgrade from Psitta 0.1 or 0.2.
  static Future<AppDependencies> initialize({VoidCallback? onContentUpdate}) async {
    final database = SqliteDatabase();
    await database.open();
    try {
      final migration = ReleaseContentMigration(database.database);
      if (await migration.isNeeded()) {
        onContentUpdate?.call();
        await migration.migrateIfNeeded();
      }
      final mediaStore = MediaStore(
        Directory(
          '${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}media',
        ),
        loadAsset: (path) async {
          final data = await rootBundle.load(path);
          return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
        },
      );
      return AppDependencies._(database, mediaStore);
    } on Object {
      await database.close();
      rethrow;
    }
  }

  Future<void> dispose() => _database.close();
}
