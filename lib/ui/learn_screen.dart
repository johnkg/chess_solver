import 'package:flutter/material.dart';

import '../engine/piece.dart';
import '../engine/position.dart';
import 'board_view.dart';
import 'piece_painter.dart';
import '../lessons/lessons.dart';
import 'labels.dart';
import 'layout.dart';
import 'lesson_screen.dart';
import 'progress_store.dart';
import 'settings_screen.dart';
import 'widgets.dart';

/// Which lessons the Learn tab shows.
enum LearnFilter {
  all('All', null),
  basics('Basics', {1, 2, 3, 4}),
  openings('Openings', {8}),
  middlegame('Middlegame', {6}),
  endgames('Endgames', {5}),
  games('Games', {7});

  const LearnFilter(this.label, this.levels);

  final String label;

  /// Curriculum levels shown, or null for all of them.
  final Set<int>? levels;
}

/// Lessons grouped by curriculum level.
class LearnScreen extends StatefulWidget {
  const LearnScreen({super.key, this.progress});

  final ProgressStore? progress;

  @override
  State<LearnScreen> createState() => _LearnScreenState();
}

class _LearnScreenState extends State<LearnScreen> {
  LearnFilter _filter = LearnFilter.all;

  void _open(BuildContext context, Lesson lesson) {
    widget.progress?.markViewed(lesson.id);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LessonScreen(lesson: lesson, progress: widget.progress),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final shown = [
      for (final l in lessons)
        if (_filter.levels == null || _filter.levels!.contains(l.level)) l,
    ];
    final levels = {for (final l in shown) l.level}.toList()..sort();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Learn chess'),
        actions: [SettingsButton(progress: widget.progress)],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListenableBuilder(
              listenable: Listenable.merge([widget.progress]),
              builder: (context, _) => ListView(
                padding: screenPadding,
                children: [
                  if (_filter == LearnFilter.all) ...[
                    _featured(context),
                    gapLarge,
                  ],
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final f in LearnFilter.values)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(f.label),
                              selected: _filter == f,
                              onSelected: (_) => setState(() => _filter = f),
                            ),
                          ),
                      ],
                    ),
                  ),
                  for (final level in levels) ...[
                    SectionLabel(levelTitle(level)),
                    for (final lesson in shown.where((l) => l.level == level))
                      RowCard(
                        leading: _badge(context, lesson),
                        title: lesson.title,
                        subtitle: lesson.tagline,
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _open(context, lesson),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _badge(BuildContext context, Lesson lesson) {
    final colors = Theme.of(context).colorScheme;
    final piece = switch (lesson.id) {
      'pawn' || 'pawn-capture' || 'en-passant' => pawn,
      'bishop' => bishop,
      'rook' => rook,
      'queen' || 'promotion' => queen,
      'king' || 'castling-rule' => king,
      _ => knight,
    };
    final viewed = widget.progress?.viewed(lesson.id) ?? false;
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: viewed ? colors.primary : colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(9),
      ),
      child: viewed
          ? Icon(
              Icons.check_rounded,
              color: colors.onPrimary,
              semanticLabel: 'Viewed',
            )
          : CustomPaint(painter: PiecePainter(piece)),
    );
  }

  Widget _featured(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final unseen = lessons.where(
      (l) => !(widget.progress?.viewed(l.id) ?? false),
    );
    final lesson = unseen.firstOrNull ?? lessons.first;
    final count = lessons.length - unseen.length;
    void open() => _open(context, lesson);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        count == lessons.length ? 'REVIEW' : 'UP NEXT',
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.3,
                          color: theme.brightness == Brightness.dark
                              ? colors.primary
                              : const Color(0xff446828),
                        ),
                      ),
                      gapSmall,
                      Text(lesson.title, style: theme.textTheme.headlineSmall),
                      gapTiny,
                      Text(
                        lesson.tagline,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox.square(
                  dimension: (MediaQuery.sizeOf(context).width * .32).clamp(
                    88.0,
                    164.0,
                  ),
                  child: ExcludeSemantics(
                    child: GestureDetector(
                      onTap: open,
                      child: BoardView(
                        position: Position.fromFen(lesson.fen),
                        flipped: lesson.side == 'black',
                        selected: lesson.square == null
                            ? null
                            : parseSquare(lesson.square!),
                        targets: lesson.targets.map(parseSquare).toSet(),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            gapLarge,
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: open,
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Open lesson'),
              ),
            ),
            gapMedium,
            Row(
              children: [
                Expanded(
                  child: LinearProgressIndicator(
                    value: count / lessons.length,
                    backgroundColor: colors.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(4),
                    minHeight: 6,
                  ),
                ),
                gapSmallHorizontal,
                Text(
                  '$count of ${lessons.length} viewed',
                  style: theme.textTheme.labelMedium,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
