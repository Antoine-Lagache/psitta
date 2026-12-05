import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:psitta/ui/screens/home/home_content.dart';

void main() {
  testWidgets('explains how to enable sessions when every type is disabled', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomeContent(
            overviews: const [],
            onRefresh: () async {},
            onSessionSelected: (_) {},
            onSessionAbandon: (_) {},
          ),
        ),
      ),
    );

    expect(find.textContaining('No session type is enabled'), findsOneWidget);
    expect(find.textContaining('Settings → Sessions'), findsOneWidget);
  });
}
