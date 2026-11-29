import 'package:psitta/infrastructure/persistence/dao/app_setting_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/bank_change_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/learning_bank_dao.dart';
import 'package:psitta/domain/learning_bank/bank_entity_identity.dart';
import 'package:psitta/infrastructure/persistence/repositories/learning_bank_repository.dart';
import 'package:sqlite_async/sqlite_async.dart' as sqlite;

/// Resolves local settings first, then the installed bank's default profile.
/// Application defaults remain with the feature consuming the setting.
final class AppSettingRepository {
  final sqlite.SqliteDatabase database;
  final _settings = AppSettingDao();

  AppSettingRepository(this.database);

  Future<String?> get(String key) =>
      database.readTransaction((tx) => _settings.get(tx, key));

  Future<String?> getEffective(String key) {
    return database.readTransaction((tx) async {
      final local = await _settings.get(tx, key);
      if (local != null) return local;
      // Preserve the review-limit preference from older releases.
      if (key == 'sessions.reviews.max_count.v2') {
        final legacy = await _settings.get(tx, 'sessions.reviews.max_count');
        if (legacy != null) return legacy == '9999' ? '-1' : legacy;
      }
      final banks = await LearningBankDao().getAll(tx);
      if (banks.isEmpty) return null;
      if (banks.length != 1) {
        throw StateError('Expected exactly one installed learning bank');
      }
      final state = await LearningBankRepository(database).getStateAt(
        tx,
        banks.single.headCommitUid,
      );
      final ref = state.activeEntities[SettingIdentity(('default', key))];
      if (ref == null) return null;
      final change = await BankChangeDao().getById(tx, ref);
      if (change == null) throw StateError('Missing bank setting: $key');
      return change.payload['value'].toString();
    });
  }

  Future<void> set(String key, String value) =>
      database.writeTransaction((tx) => _settings.set(tx, key, value));

  Future<void> setAll(Map<String, String> values) =>
      database.writeTransaction((tx) => _settings.setAll(tx, values));
}
