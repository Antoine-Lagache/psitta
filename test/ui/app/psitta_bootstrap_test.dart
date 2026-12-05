import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:psitta/app_dependencies.dart';
import 'package:psitta/ui/app/psitta_bootstrap.dart';

void main() {
  testWidgets('explains the wait while content is updated', (tester) async {
    final initialized = Completer<AppDependencies>();
    void Function()? reportUpdate;
    await tester.pumpWidget(
      MaterialApp(
        home: PsittaBootstrap(
          initializeDependencies: ({onContentUpdate}) {
            reportUpdate = onContentUpdate;
            return initialized.future;
          },
        ),
      ),
    );

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Updating learning content…'), findsNothing);

    reportUpdate!();
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Updating learning content…'), findsOneWidget);
    expect(find.textContaining('Your progress is kept.'), findsOneWidget);
  });
}
