import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:psitta/ui/screens/settings/about_screen.dart';
import 'package:psitta/ui/screens/settings/settings_screen.dart';

void main() {
  testWidgets('opens the About screen from Settings', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SettingsScreen())));

    expect(find.text('Settings'), findsNothing);
    expect(find.text('Color theme'), findsOne);

    await tester.tap(find.text('About'));
    await tester.pumpAndSettle();

    expect(find.text('About Psitta'), findsOne);
    expect(find.text('Created by Antoine Lagache.'), findsOne);
  });

  testWidgets('keeps the About button beside the tabs on a narrow phone', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SettingsScreen())));

    expect(find.text('General'), findsOne);
    expect(find.text('Sessions'), findsOne);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('About Psitta'));
    await tester.pumpAndSettle();
    expect(find.text('Created by Antoine Lagache.'), findsOne);
  });

  testWidgets('opens the website and GitHub links', (tester) async {
    final openedUris = <Uri>[];

    await tester.pumpWidget(
      MaterialApp(
        home: AboutScreen(
          linkLauncher: (uri) async {
            openedUris.add(uri);
            return true;
          },
        ),
      ),
    );

    await tester.tap(find.text('Psitta website'));
    await tester.pump();
    await tester.tap(find.text('GitHub'));
    await tester.pump();

    expect(
      openedUris,
      equals([
        Uri.parse('https://psitta.net'),
        Uri.parse('https://github.com/Antoine-Lagache/psitta'),
      ]),
    );
  });

  testWidgets('makes a link error selectable', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: AboutScreen(linkLauncher: (_) async => false)),
    );

    await tester.tap(find.text('Psitta website'));
    await tester.pumpAndSettle();

    expect(find.text('Unable to open link'), findsOne);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is SelectableText &&
            widget.data?.contains('https://psitta.net') == true,
      ),
      findsOne,
    );
  });

  testWidgets('opens the offline license viewer from About', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: AboutScreen()));
    await tester.ensureVisible(find.text('Sources and licenses'));
    await tester.tap(find.text('Sources and licenses'));
    await tester.pumpAndSettle();

    expect(find.byType(LicensePage), findsOne);
    expect(
      find.text('Software: MIT. Learning content: see the source notices below.'),
      findsOne,
    );
  });

  testWidgets('shows unexpected launch errors without hiding their details', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AboutScreen(
          linkLauncher: (_) async => throw StateError('launcher unavailable'),
        ),
      ),
    );

    await tester.tap(find.text('GitHub'));
    await tester.pumpAndSettle();

    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is SelectableText &&
            widget.data?.contains('launcher unavailable') == true,
      ),
      findsOne,
    );
  });
}
