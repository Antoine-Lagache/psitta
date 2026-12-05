import 'package:psitta/domain/identity/entity_id.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:psitta/application/controllers/session_controller.dart';
import 'package:psitta/application/models/content/content.dart';
import 'package:psitta/application/models/content/field_definition.dart';
import 'package:psitta/application/models/session/session_overview.dart';
import 'package:psitta/application/models/session/start_session_result.dart';
import 'package:psitta/domain/sessions/session_type.dart';
import 'package:psitta/domain/srs/grade.dart';
import 'package:psitta/ui/presentation/content/content_renderer.dart';
import 'package:psitta/ui/screens/home/home_screen.dart';
import 'package:psitta/ui/screens/home/session_overview_card.dart';

void main() {
  testWidgets('abandon action removes a paused session after confirmation', (
    tester,
  ) async {
    final controller = _TransitionSessionController()
      ..persistedActiveType = SessionType.wordSession;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomeScreen(
            sessionController: controller,
            contentRenderer: _TestContentRenderer(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Daily recommendation'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('try to complete one Words session and one Sentences session'),
      findsOneWidget,
    );
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    expect(
      tester
          .widgetList<SessionOverviewCard>(find.byType(SessionOverviewCard))
          .map((card) => card.overview.sessionType)
          .take(2)
          .toList(),
      [SessionType.characterSession, SessionType.wordSession],
    );

    final wordCard = find.byWidgetPredicate(
      (widget) =>
          widget is SessionOverviewCard &&
          widget.overview.sessionType == SessionType.wordSession,
    );
    final abandonButton = find.descendant(
      of: wordCard,
      matching: find.text('Abandon session'),
    );
    await tester.ensureVisible(abandonButton);
    await tester.pumpAndSettle();
    await tester.tap(abandonButton);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Answers already submitted keep their exercise progress.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Abandon session').last);
    await tester.pumpAndSettle();

    expect(controller.abandoned, [SessionType.wordSession]);
    expect(
      find.descendant(of: wordCard, matching: find.text('Start new session')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}

class _TransitionSessionController implements SessionController {
  bool _active = false;
  final Completer<void> finishPause = Completer<void>();
  final started = <SessionType>[];
  SessionType? persistedActiveType;
  final abandoned = <SessionType>[];

  @override
  Future<List<SessionOverview>> getSessionOverviews() async => [
    for (final type in SessionType.values)
      SessionOverview(
        sessionType: type,
        newExerciseCount: 5,
        reviewExerciseCount: 0,
        hasActiveSession: persistedActiveType == type,
      ),
  ];

  @override
  Future<bool> abandonSession(SessionType type) async {
    abandoned.add(type);
    if (persistedActiveType == type) persistedActiveType = null;
    return true;
  }

  @override
  bool get hasActiveSession => _active;

  @override
  Future<StartSessionResult> startNewSession(SessionType type) async {
    started.add(type);
    _active = true;
    return StartSessionResult.started;
  }

  @override
  Future<Content> getCurrentExerciseContent() async =>
      Content(id: ContentId((CommitUid('test'), 1)), fields: []);

  @override
  int get remainingExerciseCount {
    if (!_active) throw StateError('A session must be active first');
    return 1;
  }

  @override
  int get remainingTrainingCount {
    if (!_active) throw StateError('A session must be active first');
    return 0;
  }

  @override
  List<Grade> getCurrentExerciseAllowedGrade() => [Grade.good];

  @override
  bool get currentExerciseHasPreviewInterval => false;

  @override
  bool get currentExerciseHasDrawingArea => false;

  @override
  Future<void> pauseSession() {
    _active = false;
    return finishPause.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestContentRenderer implements ContentRenderer {
  @override
  Future<Widget> render(Content content, FieldSide side) async =>
      Text(side == FieldSide.front ? 'Front' : 'Back');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
