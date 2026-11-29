import 'package:psitta/infrastructure/persistence/repositories/app_setting_repository.dart';

/// Generic key/value access for application settings.
///
/// Setting names, defaults and validation belong to the UI/features using
/// them; this controller deliberately does not define a catalogue of settings.
class SettingsController {
  final AppSettingRepository _settings;

  SettingsController(this._settings);

  Future<String?> get(String key) => _settings.getEffective(key);

  Future<void> set(String key, String value) => _settings.set(key, value);
}
