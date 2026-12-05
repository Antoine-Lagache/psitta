import 'dart:async';

import 'package:flutter/material.dart';
import 'package:psitta/application/controllers/settings_controller.dart';
import 'package:psitta/domain/learning_bank/session_profile.dart';
import 'package:psitta/ui/presentation/load_error_content.dart';
import 'package:psitta/ui/screens/settings/settings_controls.dart';

/// Session settings of the installed bank, organised as profiles.
///
/// Preset profiles are read-only; only the custom profile can be edited.
class BankSettingsPage extends StatefulWidget {
  final SettingsController settingsController;
  final VoidCallback? onSessionSettingsChanged;

  const BankSettingsPage({
    required this.settingsController,
    this.onSessionSettingsChanged,
    super.key,
  });

  @override
  State<BankSettingsPage> createState() => BankSettingsPageState();
}

class BankSettingsPageState extends State<BankSettingsPage> {
  static const _typeLabels = {
    'character': ('Kana', 'kana'),
    'word': ('Words', 'words'),
    'sentence': ('Sentences', 'sentences'),
  };

  SessionProfiles? _profiles;
  Object? _loadError;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    unawaited(reload());
  }

  /// Reloads the profiles, for instance after a database restore.
  Future<void> reload() async {
    try {
      final profiles = await widget.settingsController.getSessionProfiles();
      if (mounted) {
        setState(() {
          _profiles = profiles;
          _loadError = null;
        });
      }
    } on Object catch (error) {
      if (mounted) setState(() => _loadError = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = _loadError;
    if (error != null) {
      return LoadErrorContent(
        message: 'The session settings could not be loaded.',
        error: error,
        onRetry: reload,
      );
    }
    final profiles = _profiles;
    if (profiles == null) return const Center(child: CircularProgressIndicator());
    final active = profiles.active;
    return SettingsPageList(
      children: [
        _buildProfileSection(context, profiles),
        _buildValuesSection(context, profiles, active),
      ],
    );
  }

  Widget _buildProfileSection(BuildContext context, SessionProfiles profiles) {
    final textTheme = Theme.of(context).textTheme;
    return SettingsSection(
      title: 'Session profile',
      icon: Icons.tune,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final profile in profiles.profiles)
                ChoiceChip(
                  label: Text(profile.title),
                  selected: profile.id == profiles.activeProfileId,
                  onSelected: _saving ? null : (_) => _select(profiles, profile.id),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            profiles.active.isEditable
                ? 'Your own values, editable below. '
                      'Applies to the next sessions you start.'
                : 'Preset values, shown below. '
                      'Applies to the next sessions you start.',
            style: textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _buildValuesSection(
    BuildContext context,
    SessionProfiles profiles,
    SessionProfile profile,
  ) {
    final values = profile.values;
    return SettingsSection(
      title: profile.title,
      icon: profile.isEditable ? Icons.edit_outlined : Icons.lock_outline,
      action: profile.isEditable
          ? TextButton.icon(
              onPressed: !_saving && profiles.locallyModifiedIds.contains(profile.id)
                  ? _confirmReset
                  : null,
              icon: const Icon(Icons.restart_alt),
              label: const Text('Restore defaults'),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: profile.isEditable
            ? _editableValues(context, profile)
            : [
                _ValueRow(
                  label: 'Maximum reviews per session',
                  value: _reviewLabel(values.maxReviewCount),
                ),
                for (final type in SessionProfileValues.exerciseTypes) ...[
                  const Divider(height: 16),
                  _ValueRow(
                    label: '${_typeLabels[type]!.$1} sessions',
                    value: values.isHidden(type) ? 'Disabled' : 'Enabled',
                  ),
                  if (!values.isHidden(type))
                    _ValueRow(
                      label: 'New ${_typeLabels[type]!.$2} per session',
                      value: '${values.newCountFor(type)}',
                    ),
                ],
              ],
      ),
    );
  }

  List<Widget> _editableValues(BuildContext context, SessionProfile profile) {
    final enabled = !_saving;
    final values = profile.values;
    return [
      NumericSliderSetting(
        key: ValueKey('${profile.id}-reviews'),
        label: 'Maximum reviews per session',
        value: values.maxReviewCount,
        minValue: SessionProfileValues.unlimitedReviews,
        maxValue: SessionProfileValues.maxCount,
        sliderMax: 100,
        enabled: enabled,
        allowNegative: true,
        helperText: 'Type -1 for no limit.',
        onChanged: (count) => _update(values.copyWith(maxReviewCount: count)),
      ),
      for (final type in SessionProfileValues.exerciseTypes) ...[
        const Divider(height: 24),
        Row(
          children: [
            Expanded(
              child: Text(
                '${_typeLabels[type]!.$1} sessions',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            Text(values.isHidden(type) ? 'Disabled' : 'Enabled'),
            const SizedBox(width: 12),
            Switch(
              value: !values.isHidden(type),
              onChanged: enabled
                  ? (shown) => _update(
                      values.copyWith(
                        hiddenExerciseTypes: shown
                            ? ({...values.hiddenExerciseTypes}..remove(type))
                            : {...values.hiddenExerciseTypes, type},
                      ),
                    )
                  : null,
            ),
          ],
        ),
        if (!values.isHidden(type))
          NumericSliderSetting(
            key: ValueKey('${profile.id}-new-$type'),
            label: 'New ${_typeLabels[type]!.$2} per session',
            value: values.newCountFor(type),
            minValue: 0,
            maxValue: SessionProfileValues.maxCount,
            sliderMax: 25,
            enabled: enabled,
            allowNegative: false,
            onChanged: (count) =>
                _update(values.copyWith(newCounts: {...values.newCounts, type: count})),
          ),
      ],
    ];
  }

  String _reviewLabel(int count) =>
      count == SessionProfileValues.unlimitedReviews ? 'No limit' : '$count';

  Future<void> _select(SessionProfiles profiles, String id) async {
    if (id == profiles.activeProfileId) return;
    await _write(() => widget.settingsController.selectSessionProfile(id));
  }

  Future<void> _update(SessionProfileValues values) =>
      _write(() => widget.settingsController.updateCustomProfile(values));

  Future<void> _confirmReset() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Restore default values?'),
        content: const Text(
          'The Custom profile returns to the values provided with this bank.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _write(widget.settingsController.resetCustomProfile);
    }
  }

  Future<void> _write(Future<void> Function() operation) async {
    setState(() => _saving = true);
    try {
      await operation();
      widget.onSessionSettingsChanged?.call();
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Setting could not be saved: $error')));
      }
    } finally {
      await reload();
      if (mounted) setState(() => _saving = false);
    }
  }
}

/// A read-only setting: its label and its value on one line.
class _ValueRow extends StatelessWidget {
  final String label;
  final String value;

  const _ValueRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          const SizedBox(width: 16),
          Text(value, style: Theme.of(context).textTheme.titleSmall),
        ],
      ),
    );
  }
}
