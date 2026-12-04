import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:psitta/application/controllers/progress_controller.dart'
    show ProgressController;
import 'package:psitta/application/controllers/settings_controller.dart';
import 'package:psitta/domain/time/day_start.dart';
import 'package:psitta/ui/screens/settings/about_screen.dart';
import 'package:psitta/ui/screens/settings/settings_controls.dart';
import 'package:psitta/ui/theme/app_theme.dart';

/// Settings shared by the whole application: appearance, learning day and data.
class GeneralSettingsPage extends StatefulWidget {
  final SettingsController? settingsController;
  final ProgressController? progressController;
  final ValueNotifier<AppThemeVariant>? themeVariant;
  final VoidCallback? onDayStartChanged;
  final VoidCallback? onProgressChanged;
  final VoidCallback? onSettingsRestored;

  const GeneralSettingsPage({
    this.settingsController,
    this.progressController,
    this.themeVariant,
    this.onDayStartChanged,
    this.onProgressChanged,
    this.onSettingsRestored,
    super.key,
  });

  @override
  State<GeneralSettingsPage> createState() => _GeneralSettingsPageState();
}

class _GeneralSettingsPageState extends State<GeneralSettingsPage> {
  AppThemeVariant _theme = AppThemeVariant.light;
  DayStart _dayStart = DayStart.defaultValue;
  bool _loading = true;
  bool _dataOperationInProgress = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadSettings());
  }

  Future<void> _loadSettings() async {
    final settings = widget.settingsController;
    if (settings != null) {
      _theme = _themeFromString(await settings.getTheme());
      _dayStart = await settings.getDayStart();
      widget.themeVariant?.value = _theme;
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    return SettingsPageList(
      children: [
        _buildAppearanceSection(context),
        _buildLearningDaySection(context),
        _buildDataSection(context),
        Card(
          child: ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('About Psitta'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => const AboutScreen())),
          ),
        ),
      ],
    );
  }

  Widget _buildAppearanceSection(BuildContext context) {
    return SettingsSection(
      title: 'Appearance',
      icon: Icons.palette_outlined,
      child: DropdownButtonFormField<AppThemeVariant>(
        key: ValueKey(_theme),
        initialValue: _theme,
        decoration: const InputDecoration(labelText: 'Color theme'),
        items: const [
          DropdownMenuItem(value: AppThemeVariant.light, child: Text('Light')),
          DropdownMenuItem(value: AppThemeVariant.dark, child: Text('Dark')),
          DropdownMenuItem(value: AppThemeVariant.psitta, child: Text('Psitta')),
        ],
        onChanged: _loading
            ? null
            : (value) {
                if (value != null) _saveTheme(value);
              },
      ),
    );
  }

  Widget _buildLearningDaySection(BuildContext context) {
    final time = TimeOfDay(hour: _dayStart.hour, minute: _dayStart.minute);
    return SettingsSection(
      title: 'Learning day',
      icon: Icons.schedule_outlined,
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('New day starts at'),
        subtitle: const Text(
          'Sessions before this time count for the previous day, '
          'in the daily streak and in statistics.',
        ),
        trailing: OutlinedButton(
          onPressed: _loading ? null : () => _pickDayStart(time),
          child: Text(time.format(context)),
        ),
      ),
    );
  }

  Future<void> _pickDayStart(TimeOfDay current) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: current,
      helpText: 'New day starts at',
    );
    if (picked == null) return;
    final value = DayStart(hour: picked.hour, minute: picked.minute);
    if (value == _dayStart) return;
    setState(() => _dayStart = value);
    await _save(() => widget.settingsController?.setDayStart(value));
    widget.onDayStartChanged?.call();
  }

  Widget _buildDataSection(BuildContext context) {
    return SettingsSection(
      title: 'Data and progress',
      icon: Icons.storage_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_dataOperationInProgress) ...[
            const LinearProgressIndicator(),
            const SizedBox(height: 12),
          ],
          const Text(
            'Reset learning progress or save and restore a complete database backup.',
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _dataOperationInProgress || widget.progressController == null
                ? null
                : _confirmProgressReset,
            icon: const Icon(Icons.restart_alt),
            label: const Text('Reset progress'),
          ),
          OutlinedButton.icon(
            onPressed: _dataOperationInProgress || widget.progressController == null
                ? null
                : _showBackupOptions,
            icon: const Icon(Icons.backup_outlined),
            label: const Text('Save or restore database'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmProgressReset() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Reset all progress?'),
        content: const Text(
          'This deletes all exercise progress, answer history, session statistics, '
          'and your daily streak. Your exercise content and settings will remain. '
          'This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Reset progress'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _runDataOperation(() async {
      await widget.progressController?.resetAllProgress();
      widget.onProgressChanged?.call();
    }, successMessage: 'Learning progress reset.');
  }

  Future<void> _showBackupOptions() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.save_alt),
              title: const Text('Save a backup file'),
              onTap: () => Navigator.pop(context, 'save'),
            ),
            ListTile(
              leading: const Icon(Icons.restore),
              title: const Text('Restore from a backup file'),
              onTap: () => Navigator.pop(context, 'restore'),
            ),
          ],
        ),
      ),
    );
    if (action == 'save') await _saveDatabaseBackup();
    if (action == 'restore') await _restoreDatabaseBackup();
  }

  Future<void> _saveDatabaseBackup() async {
    var saved = false;
    await _runDataOperation(
      () async {
        final bytes = await widget.progressController?.createDatabaseBackup();
        if (bytes == null) return;
        final result = await FilePicker.saveFile(
          dialogTitle: 'Save Psitta database backup',
          fileName: 'psitta-backup.db',
          bytes: bytes,
        );
        saved = result != null;
      },
      successMessage: 'Database backup saved.',
      showSuccess: () => saved,
    );
  }

  Future<void> _restoreDatabaseBackup() async {
    PlatformFile? file;
    try {
      file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['db'],
      );
    } on Object catch (error) {
      _showDataOperationError(error);
      return;
    }
    if (!mounted) return;
    if (file == null) return;
    final selectedFile = file;
    Uint8List backupBytes;
    int backupVersion;
    setState(() => _dataOperationInProgress = true);
    try {
      backupBytes = await selectedFile.readAsBytes();
      backupVersion = await widget.progressController!.inspectDatabaseBackup(backupBytes);
    } on Object catch (error) {
      _showDataOperationError(error);
      return;
    } finally {
      if (mounted) setState(() => _dataOperationInProgress = false);
    }
    if (!mounted) return;
    final migrationRequired =
        backupVersion < widget.progressController!.currentSchemaVersion;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          migrationRequired
              ? 'Migrate and restore this backup?'
              : 'Restore this database?',
        ),
        content: Text(
          migrationRequired
              ? 'This backup uses database version $backupVersion. Psitta will '
                    'automatically migrate a temporary copy to version '
                    '${widget.progressController!.currentSchemaVersion} before '
                    'restoring it. This replaces all current content, settings, '
                    'progress, and statistics.'
              : 'Restoring replaces all current content, settings, progress, and '
                    'statistics with the selected backup.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(migrationRequired ? 'Migrate and restore' : 'Restore'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _runDataOperation(() async {
      await widget.progressController!.restoreDatabaseBackup(
        backupBytes,
        allowMigration: migrationRequired,
      );
      widget.onProgressChanged?.call();
      await _loadSettings();
      widget.onSettingsRestored?.call();
    }, successMessage: 'Database restored.');
  }

  Future<void> _runDataOperation(
    Future<void> Function() operation, {
    required String successMessage,
    bool Function()? showSuccess,
  }) async {
    setState(() => _dataOperationInProgress = true);
    try {
      await operation();
      if (!mounted) return;
      if (showSuccess?.call() != false) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(successMessage)));
      }
    } on Object catch (error) {
      _showDataOperationError(error);
    } finally {
      if (mounted) setState(() => _dataOperationInProgress = false);
    }
  }

  void _showDataOperationError(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Operation failed: $error')));
  }

  Future<void> _saveTheme(AppThemeVariant value) async {
    setState(() => _theme = value);
    widget.themeVariant?.value = value;
    await _save(() => widget.settingsController?.setTheme(_themeToString(value)));
  }

  Future<void> _save(Future<void>? Function() write) async {
    try {
      await write();
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Setting could not be saved: $error')));
    }
  }

  static AppThemeVariant _themeFromString(String? value) => switch (value) {
    'dark' => AppThemeVariant.dark,
    'psitta' => AppThemeVariant.psitta,
    _ => AppThemeVariant.light,
  };

  static String _themeToString(AppThemeVariant value) => switch (value) {
    AppThemeVariant.light => 'light',
    AppThemeVariant.dark => 'dark',
    AppThemeVariant.psitta => 'psitta',
  };
}
