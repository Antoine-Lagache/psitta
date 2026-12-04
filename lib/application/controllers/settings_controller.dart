import 'package:psitta/domain/learning_bank/session_profile.dart';
import 'package:psitta/domain/time/day_start.dart';
import 'package:psitta/infrastructure/persistence/repositories/app_setting_repository.dart';
import 'package:psitta/infrastructure/persistence/repositories/session_profile_repository.dart';

/// Typed access to global application settings and to the bank's session
/// profiles. Defaults live with the settings, not in the UI.
class SettingsController {
  static const _themeKey = 'appearance.theme';

  final AppSettingRepository _settings;
  final SessionProfileRepository _profiles;

  SettingsController(this._settings, this._profiles);

  /// Stored theme name (`light`, `dark` or `psitta`), or null if never set.
  Future<String?> getTheme() => _settings.get(_themeKey);

  Future<void> setTheme(String name) => _settings.set(_themeKey, name);

  Future<DayStart> getDayStart() => _settings.getDayStart();

  Future<void> setDayStart(DayStart value) => _settings.setDayStart(value);

  Future<SessionProfiles> getSessionProfiles() => _profiles.getProfiles();

  Future<void> selectSessionProfile(String profileId) =>
      _profiles.selectProfile(profileId);

  Future<void> updateCustomProfile(SessionProfileValues values) =>
      _profiles.updateCustom(values);

  Future<void> resetCustomProfile() => _profiles.resetCustom();
}
