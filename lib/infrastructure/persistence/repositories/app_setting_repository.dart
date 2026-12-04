import 'package:psitta/domain/time/day_start.dart';
import 'package:psitta/infrastructure/persistence/dao/app_setting_dao.dart';
import 'package:sqlite_async/sqlite_async.dart' as sqlite;

/// Global application settings and streak state, stored outside any bank.
/// Bank-scoped session settings belong to [SessionProfileRepository].
final class AppSettingRepository {
  final sqlite.SqliteDatabase database;
  static const dayStartKey = 'learning.day_start';

  final _settings = AppSettingDao();

  AppSettingRepository(this.database);

  Future<String?> get(String key) =>
      database.readTransaction((tx) => _settings.get(tx, key));

  Future<void> set(String key, String value) =>
      database.writeTransaction((tx) => _settings.set(tx, key, value));

  /// Start of the learning day, used by the streak and the statistics.
  Future<DayStart> getDayStart() async =>
      DayStart.tryParse(await get(dayStartKey)) ?? DayStart.defaultValue;

  Future<void> setDayStart(DayStart value) => set(dayStartKey, value.format());

  Future<void> setAll(Map<String, String> values) =>
      database.writeTransaction((tx) => _settings.setAll(tx, values));
}
