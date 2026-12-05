import 'package:flutter/material.dart';
import 'package:psitta/application/controllers/progress_controller.dart'
    show ProgressController;
import 'package:psitta/application/controllers/settings_controller.dart';
import 'package:psitta/ui/screens/settings/about_screen.dart';
import 'package:psitta/ui/screens/settings/bank_settings_page.dart';
import 'package:psitta/ui/screens/settings/general_settings_page.dart';
import 'package:psitta/ui/theme/app_theme.dart';

/// Settings in two pages: global application settings and the bank's
/// session settings. The About button stays beside the tabs on both pages.
class SettingsScreen extends StatefulWidget {
  final SettingsController? settingsController;
  final ProgressController? progressController;
  final ValueNotifier<AppThemeVariant>? themeVariant;
  final VoidCallback? onSessionSettingsChanged;
  final VoidCallback? onDayStartChanged;
  final VoidCallback? onProgressChanged;

  const SettingsScreen({
    this.settingsController,
    this.progressController,
    this.themeVariant,
    this.onSessionSettingsChanged,
    this.onDayStartChanged,
    this.onProgressChanged,
    super.key,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _bankPage = GlobalKey<BankSettingsPageState>();

  @override
  Widget build(BuildContext context) {
    final settings = widget.settingsController;
    return DefaultTabController(
      length: 2,
      child: SafeArea(
        child: Column(
          children: [
            Container(
              color:
                  Theme.of(context).navigationBarTheme.backgroundColor ??
                  Theme.of(context).colorScheme.surfaceContainer,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Row(
                    children: [
                      const Expanded(
                        child: TabBar(
                          tabs: [
                            _PageTab(icon: Icons.settings_outlined, label: 'General'),
                            _PageTab(icon: Icons.school_outlined, label: 'Sessions'),
                          ],
                        ),
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: _AboutButton(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: TabBarView(
                children: [
                  GeneralSettingsPage(
                    settingsController: settings,
                    progressController: widget.progressController,
                    themeVariant: widget.themeVariant,
                    onDayStartChanged: widget.onDayStartChanged,
                    onProgressChanged: widget.onProgressChanged,
                    onSettingsRestored: () {
                      _bankPage.currentState?.reload();
                      widget.onSessionSettingsChanged?.call();
                    },
                  ),
                  if (settings == null)
                    const SizedBox.shrink()
                  else
                    BankSettingsPage(
                      key: _bankPage,
                      settingsController: settings,
                      onSessionSettingsChanged: widget.onSessionSettingsChanged,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens [AboutScreen]; only its icon is shown when the screen is narrow,
/// so the tabs keep room for their labels.
class _AboutButton extends StatelessWidget {
  static const _labelMinWidth = 480.0;

  const _AboutButton();

  @override
  Widget build(BuildContext context) {
    void open() => Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const AboutScreen()));
    if (MediaQuery.sizeOf(context).width < _labelMinWidth) {
      return IconButton(
        onPressed: open,
        tooltip: 'About Psitta',
        icon: const Icon(Icons.info_outline),
      );
    }
    return TextButton.icon(
      onPressed: open,
      icon: const Icon(Icons.info_outline),
      label: const Text('About'),
    );
  }
}

/// A tab with its icon beside the label, so the bar stays low.
class _PageTab extends StatelessWidget {
  final IconData icon;
  final String label;

  const _PageTab({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Tab(
      height: 52,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20),
          const SizedBox(width: 8),
          Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
        ],
      ),
    );
  }
}
