import 'package:flutter/material.dart';
import 'package:psitta/application/models/session/session_overview.dart';
import 'package:psitta/ui/screens/home/session_overview_card.dart';
import 'package:psitta/domain/sessions/session_type.dart';
import 'package:psitta/ui/presentation/info_button.dart';

/// Displays the successfully loaded content of the home screen.
class HomeContent extends StatelessWidget {
  final List<SessionOverview> overviews;
  final RefreshCallback onRefresh;
  final ValueChanged<SessionOverview> onSessionSelected;
  final ValueChanged<SessionOverview> onSessionAbandon;

  const HomeContent({
    required this.overviews,
    required this.onRefresh,
    required this.onSessionSelected,
    required this.onSessionAbandon,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: _buildScrollableContent(context),
    );
  }

  Widget _buildScrollableContent(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 32, 20, 32),
          children: [
            ..._buildHeader(context),
            const SizedBox(height: 28),
            if (overviews.isEmpty)
              _buildNoSessionMessage(context)
            else
              ..._buildSessionCards(),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildHeader(BuildContext context) {
    return [
      Text(
        'Choose a session',
        style: Theme.of(context).textTheme.headlineMedium?.copyWith(
          fontWeight: FontWeight.w700,
          color: Theme.of(context).colorScheme.onSurface,
        ),
      ),
      const SizedBox(height: 4),
      const InfoButton(
        label: 'Daily recommendation',
        title: 'A balanced daily routine',
        message:
            'Each day, try to complete one Words session and one Sentences session.\n\n'
            'Words teaches vocabulary one word at a time. Sentences shows the same '
            'words in context.\n\n'
            'New to Japanese? Start with Kana sessions to learn to read.\n\n'
            'A session mixes due reviews and new exercises. You can pause it and '
            'resume it later.\n\n'
            'This is only a guideline: missing a day is fine.',
      ),
    ];
  }

  /// Shown when the session profile disables every session type.
  Widget _buildNoSessionMessage(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Text(
          'No session type is enabled. To start learning, open Settings → '
          'Sessions and enable at least one session type.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
      ),
    );
  }

  List<Widget> _buildSessionCards() {
    final orderedOverviews = [...overviews]
      ..sort(
        (first, second) =>
            _displayOrder(first.sessionType).compareTo(_displayOrder(second.sessionType)),
      );

    return [
      for (var index = 0; index < orderedOverviews.length; index++) ...[
        SessionOverviewCard(
          overview: orderedOverviews[index],
          onPressed: () => onSessionSelected(orderedOverviews[index]),
          onAbandon: orderedOverviews[index].hasActiveSession
              ? () => onSessionAbandon(orderedOverviews[index])
              : null,
        ),
        if (index < orderedOverviews.length - 1) const SizedBox(height: 16),
      ],
    ];
  }

  int _displayOrder(SessionType type) => switch (type) {
    SessionType.characterSession => 0,
    SessionType.wordSession => 1,
    SessionType.sentenceSession => 2,
  };
}
