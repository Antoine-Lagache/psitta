import 'package:flutter/material.dart';
import 'package:psitta/application/controllers/progress_controller.dart';
import 'package:psitta/application/controllers/session_controller.dart';
import 'package:psitta/application/controllers/settings_controller.dart';
import 'package:psitta/application/controllers/statistic_controller.dart';
import 'package:psitta/ui/presentation/content/content_renderer.dart';
import 'package:psitta/ui/screens/home/home_screen.dart';
import 'package:psitta/ui/screens/settings/settings_screen.dart';
import 'package:psitta/ui/screens/statistics/statistics_screen.dart';
import 'package:psitta/ui/theme/app_theme.dart';

/// Hosts the main application sections and preserves their state between tabs.
class MainScreen extends StatefulWidget {
  final SessionController sessionController;
  final ProgressController progressController;
  final StatisticController statisticController;
  final SettingsController settingsController;
  final ContentRenderer contentRenderer;
  final ValueNotifier<AppThemeVariant>? themeVariant;

  const MainScreen({
    required this.sessionController,
    required this.progressController,
    required this.statisticController,
    required this.settingsController,
    required this.contentRenderer,
    this.themeVariant,
    super.key,
  });

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  final _statisticsRefreshSignal = ValueNotifier(0);
  final _homeRefreshSignal = ValueNotifier(0);
  int _selectedIndex = 0;

  @override
  void dispose() {
    _statisticsRefreshSignal.dispose();
    _homeRefreshSignal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _buildSelectedScreen(),
      bottomNavigationBar: _buildNavigationBar(),
    );
  }

  Widget _buildSelectedScreen() {
    return IndexedStack(
      index: _selectedIndex,
      children: [
        HomeScreen(
          key: const ValueKey('home'),
          sessionController: widget.sessionController,
          contentRenderer: widget.contentRenderer,
          refreshSignal: _homeRefreshSignal,
        ),
        StatisticsScreen(
          key: const ValueKey('statistics'),
          refreshSignal: _statisticsRefreshSignal,
          statisticController: widget.statisticController,
        ),
        SettingsScreen(
          key: const ValueKey('settings'),
          settingsController: widget.settingsController,
          progressController: widget.progressController,
          themeVariant: widget.themeVariant,
          onSessionSettingsChanged: () => _homeRefreshSignal.value++,
          onDayStartChanged: () => _statisticsRefreshSignal.value++,
          onProgressChanged: () {
            _homeRefreshSignal.value++;
            _statisticsRefreshSignal.value++;
          },
        ),
      ],
    );
  }

  Widget _buildNavigationBar() {
    return NavigationBar(
      selectedIndex: _selectedIndex,
      onDestinationSelected: _selectScreen,
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.home_outlined),
          selectedIcon: Icon(Icons.home),
          label: 'Home',
        ),
        NavigationDestination(
          icon: Icon(Icons.bar_chart_outlined),
          selectedIcon: Icon(Icons.bar_chart),
          label: 'Statistics',
        ),
        NavigationDestination(
          icon: Icon(Icons.settings_outlined),
          selectedIcon: Icon(Icons.settings),
          label: 'Settings',
        ),
      ],
    );
  }

  void _selectScreen(int index) {
    if (index == 1) {
      _statisticsRefreshSignal.value++;
    }
    setState(() {
      _selectedIndex = index;
    });
  }
}
