import 'package:psitta/infrastructure/persistence/dao/app_setting_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/bank_exercise_history_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/bank_session_result_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/sentence_instance_progress_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/srs_state_dao.dart';
import 'package:sqlite_async/sqlite_async.dart' as sqlite;

/// Resets learner progress while preserving content and app preferences.
class ProgressRepository {
  final sqlite.SqliteDatabase database;

  ProgressRepository(this.database);

  Future<void> resetAllProgress() {
    return database.writeTransaction((tx) async {
      await SrsStateDao().resetAll(tx);
      await SentenceInstanceProgressDao().resetAll(tx);
      await BankExerciseHistoryDao().deleteAllEntries(tx);
      await BankSessionResultDao().deleteAll(tx);
      await AppSettingDao(database).resetStreak(tx);
    });
  }
}
