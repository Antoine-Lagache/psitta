import 'package:flutter/material.dart';
import 'package:psitta/application/models/statistics/exercise_progress_counts.dart';

/// Renders the per-exercise-type counts or percentages in the statistics page.
class ExerciseProgressTable extends StatelessWidget {
  final ExerciseProgressCounts progressCounts;
  final bool showPercentages;

  const ExerciseProgressTable({
    required this.progressCounts,
    required this.showPercentages,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    const types = [
      (label: 'Words', key: 'word'),
      (label: 'Sentences', key: 'sentence'),
      (label: 'Kana', key: 'character'),
    ];
    const zero = (notStarted: 0, started: 0, mastered: 0);
    final counts = [for (final type in types) progressCounts.byType[type.key] ?? zero];
    int total(ExerciseTypeProgressCounts c) => c.notStarted + c.started + c.mastered;

    String format(ExerciseTypeProgressCounts c, int count) {
      if (!showPercentages) return '$count';
      if (total(c) == 0) return '—';
      return '${(count * 100 / total(c)).toStringAsFixed(1)}%';
    }

    final rows = [
      (label: 'New', value: (ExerciseTypeProgressCounts c) => c.notStarted),
      (label: 'Started', value: (ExerciseTypeProgressCounts c) => c.started),
      (label: 'Mastered', value: (ExerciseTypeProgressCounts c) => c.mastered),
    ];

    return Column(
      children: [
        _buildRow(context, '', [for (final type in types) type.label], isHeader: true),
        const SizedBox(height: 16),
        for (final row in rows) ...[
          _buildRow(context, row.label, [
            for (final c in counts) format(c, row.value(c)),
          ]),
          const SizedBox(height: 18),
        ],
        _buildRow(context, 'Total', [
          for (final c in counts) format(c, total(c)),
        ], emphasize: true),
        const SizedBox(height: 18),
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Mastered means FSRS stability above 30 days.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }

  /// One status row: its label, then one cell per exercise type.
  Widget _buildRow(
    BuildContext context,
    String label,
    List<String> cells, {
    bool isHeader = false,
    bool emphasize = false,
  }) {
    final textTheme = Theme.of(context).textTheme;
    final headerStyle = textTheme.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontWeight: FontWeight.w600,
    );
    final valueStyle = emphasize
        ? textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w700)
        : textTheme.bodyLarge;
    return Row(
      children: [
        Expanded(
          flex: 4,
          child: Text(
            label,
            style: textTheme.bodyMedium?.copyWith(
              fontWeight: emphasize ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
        for (final cell in cells)
          Expanded(
            flex: 5,
            child: Padding(
              padding: const EdgeInsets.only(left: 8),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(cell, style: isHeader ? headerStyle : valueStyle),
              ),
            ),
          ),
      ],
    );
  }
}
