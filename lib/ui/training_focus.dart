import 'package:flutter/material.dart';

import '../engine/daily.dart';
import '../engine/mistakes.dart';
import 'personal_puzzles.dart';
import 'progress_store.dart';

class TrainingFocus extends StatelessWidget {
  const TrainingFocus({super.key, required this.progress});

  final ProgressStore progress;

  @override
  Widget build(BuildContext context) {
    final count = progress.reviewedGames;
    final recurring = MistakeKind.values.where((kind) => progress.gamesWith(kind) >= 2);
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: const Text('Training focus'),
      subtitle: Text('$count of ${progress.savedGames.length} saved games assessed'),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListenableBuilder(
          listenable: progress,
          builder: (context, _) => progress.scheduledGames.isEmpty
              ? const SizedBox.shrink()
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Personal puzzles reviewed today · ${progress.personalReviewedToday}'),
                    Text(
                      'Each saved position counts once on your local date. Misses and hints count. '
                      'Retries and early practice add nothing.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.event_repeat),
                      label: Text('Personal reviews · ${progress.personalDue} due · ${progress.personalUpcoming} upcoming'),
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => PersonalPuzzles(progress: progress, games: progress.scheduledGames),
                      )),
                    ),
                  ],
                ),
        ),
        TextButton.icon(
          icon: const Icon(Icons.calendar_view_week),
          label: const Text('Last 7 days'),
          onPressed: () => _showActivity(context),
        ),
        if (count < 3)
          const Text('Too little evidence. Finish at least 3 assessed games in Play.')
        else if (recurring.isEmpty)
          const Text('No mistake type repeated across games. Keep playing to build your sample.')
        else
          for (final kind in recurring) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('${progress.gamesWith(kind)} of $count games · ${_drill(kind)}'),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.extension_outlined),
              label: const Text('Practice from my games'),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => PersonalPuzzles(progress: progress, kind: kind, games: progress.puzzleSources(kind)),
              )),
            ),
          ],
        Text(
          'Local 3-ply estimates from saved Play games, including practice. '
          'Older games without ratings are skipped. A mistake type must appear in at least '
          '2 different games. Repeats within one game count once.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  void _showActivity(BuildContext context) {
    final week = progress.personalWeek;
    final streak = progress.personalReviewStreak;
    final positions = progress.weeklyPositions;
    final active = week.values.whereType<int>().where((n) => n > 0).length;
    final total = week.values.whereType<int>().fold(0, (a, b) => a + b);
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Personal puzzle activity'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              streak == null
                  ? 'Review streak · Untracked'
                  : 'Recorded review streak · $streak ${streak == 1 ? 'day' : 'days'}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const Text('One new or due review per local day keeps the streak going. '
                'Yesterday’s run stays active through today. Streaks can exceed seven days. Untracked dates are unknown.'),
            const SizedBox(height: 12),
            ListenableBuilder(
              listenable: progress,
              builder: (context, _) {
                final goal = progress.goalDays;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PopupMenuButton<int>(
                      initialValue: goal,
                      tooltip: 'Edit weekly goal',
                      onSelected: progress.setGoalDays,
                      itemBuilder: (_) => [
                        const PopupMenuItem(value: 0, child: Text('Off')),
                        for (var n = 1; n <= 7; n++)
                          PopupMenuItem(value: n, child: Text(n == 1 ? '1 day' : '$n days')),
                      ],
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          goal == 0 ? 'Set weekly goal ▾' : 'Edit weekly goal ▾',
                          style: TextStyle(color: Theme.of(context).colorScheme.primary),
                        ),
                      ),
                    ),
                    if (goal > 0)
                      Text('$active of $goal active days${active >= goal ? ' · Goal met' : ''}'),
                    const Text('Each day with a recorded review counts once in the last 7 local days. '
                        'The goal tracks practice frequency. Your rating is separate.'),
                    const SizedBox(height: 12),
                  ],
                );
              },
            ),
            Text('$total reviews recorded · ${week.values.whereType<int>().length} of 7 days tracked'),
            if (positions.distinct > 0) ...[
              const SizedBox(height: 8),
              Text(
                'Distinct positions · ${positions.distinct}',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              if (positions.revisited > 0)
                Text('Revisited on separate days · ${positions.revisited}')
              else
                const Text('Return when a position is due on another day to record a revisit.'),
            ],
            const SizedBox(height: 12),
            for (final row in week.entries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Text('${dateOfDay(row.key).toIso8601String().substring(0, 10)} · ${row.value ?? "Untracked"}'),
              ),
            const SizedBox(height: 12),
            const Text('Tracking starts with the first logged personal review. '
                'Each new or due position counts once per local day, including a miss or hint. '
                'Retries and early practice do not count.'),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
        ],
      ),
    );
  }

  String _drill(MistakeKind kind) => switch (kind) {
    MistakeKind.missesMate => 'Missed mate. Solve three mate puzzles in Practice. '
        'List every check before choosing a move.',
    MistakeKind.allowsMate => 'Allowed mate. Replay a loss and pause before the final attack. '
        'Find every opposing check and a safe escape square.',
    MistakeKind.losesMaterial => 'Material loss. Retry a mistake and check which pieces '
        'would be undefended after your move.',
  };
}
