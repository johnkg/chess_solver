import 'package:flutter/material.dart';

import '../engine/opening_bookmark.dart';
import 'board_view.dart';
import 'bookmark_recall.dart';
import 'controls.dart';
import 'layout.dart';
import 'progress_store.dart';

class BookmarkAction extends StatelessWidget {
  const BookmarkAction({super.key, required this.progress, required this.id});

  final ProgressStore progress;
  final String id;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: progress,
      builder: (context, _) {
        final saved = progress.hasBookmark(id);
        return IconButton(
          tooltip: saved ? 'Remove bookmark' : 'Bookmark branch',
          icon: Icon(saved ? Icons.bookmark : Icons.bookmark_border),
          onPressed: () async {
            final ok = await progress.setBookmark(id, saved: !saved);
            if (!ok && context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Could not store this bookmark change on the device.',
                  ),
                ),
              );
            }
          },
        );
      },
    );
  }
}

class _ReviewDate extends StatelessWidget {
  const _ReviewDate(this.progress, this.id);

  final ProgressStore progress;
  final String id;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: progress,
      builder: (context, _) {
        if (!progress.hasBookmark(id)) return const Text('Unsaved · practice only');
        final due = progress.openingDue(id);
        if (due == null) return const Text('Unscheduled');
        final days = due - progress.today;
        if (days <= 0) return const Text('Review due');
        return Text(days == 1 ? 'Review tomorrow' : 'Review in $days days');
      },
    );
  }
}

void _startRecall(
  BuildContext context,
  ProgressStore progress,
  OpeningBookmark branch,
) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => BookmarkRecall(
        branch: branch,
        onReview: (clean) => progress.reviewOpening(branch.id, clean: clean),
      ),
    ),
  );
}

class OpeningBookmarks extends StatelessWidget {
  const OpeningBookmarks({super.key, required this.progress});

  final ProgressStore progress;

  @override
  Widget build(BuildContext context) {
    final saved = progress.bookmarks.reversed;
    final today = progress.today;
    OpeningBookmark? oldestDue;
    OpeningBookmark? newLine;
    var earliest = today;
    var due = 0;
    var unscheduled = 0;
    var clean = 0;
    for (final branch in saved) {
      if (progress.lastOpeningClean(branch.id) == true) clean++;
      final day = progress.openingDue(branch.id);
      if (day == null) {
        newLine ??= branch;
        unscheduled++;
      } else if (day <= today) {
        if (oldestDue == null || day < earliest) {
          earliest = day;
          oldestDue = branch;
        }
        due++;
      }
    }
    final reviewed = saved.length - unscheduled;
    final next = oldestDue ?? newLine;
    return ExpansionTile(
      subtitle: saved.isEmpty
          ? null
          : Text('$due due · $unscheduled new · ${saved.length - due - unscheduled} upcoming'),
      tilePadding: EdgeInsets.zero,
      title: Text('Opening bookmarks · ${saved.length}'),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (next != null)
          FilledButton.icon(
            icon: const Icon(Icons.psychology_outlined),
            label: Text(due > 0 ? 'Review oldest due line' : 'Test a new line'),
            onPressed: () => _startRecall(context, progress, next),
          ),
        if (progress.unreadableBookmarks > 0)
          Text('Skipped invalid lines · ${progress.unreadableBookmarks}'),
        Text(
          saved.isEmpty
              ? 'Open a recurring opening and tap the bookmark on a branch to save it here.'
              : 'Saved lines stay on this device even after a game leaves history.',
        ),
        if (saved.isNotEmpty)
          Text(
            reviewed == 0
                ? 'No recorded results yet. Finish a new line to see your recall summary.'
                : 'You recalled $clean of $reviewed reviewed lines without a miss or reveal. '
                    'Only the latest scheduled test per line counts.',
          ),
        if (unscheduled > 0)
          Text(
            unscheduled == 1
                ? '1 new line has no recorded result. It counts as neither a miss nor a success.'
                : '$unscheduled new lines have no recorded result. They count as neither misses nor successes.',
          ),
        for (final branch in saved)
          ListTile(
            title: Text(branch.line),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(branch.blackSide ? 'As Black' : 'As White'),
                _ReviewDate(progress, branch.id),
              ],
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => _SavedLine(branch: branch, progress: progress),
              ),
            ),
          ),
      ],
    );
  }
}

class _SavedLine extends StatefulWidget {
  const _SavedLine({required this.branch, required this.progress});

  final OpeningBookmark branch;
  final ProgressStore progress;

  @override
  State<_SavedLine> createState() => _SavedLineState();
}

class _SavedLineState extends State<_SavedLine> {
  late int _ply = widget.branch.moves.length;

  @override
  Widget build(BuildContext context) {
    final branch = widget.branch;
    final last = _ply == 0 ? null : branch.moves[_ply - 1];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Opening line'),
        actions: [BookmarkAction(progress: widget.progress, id: branch.id)],
      ),
      body: SafeArea(
        child: ListView(
          padding: screenPadding,
          children: [
            Text(branch.line, style: Theme.of(context).textTheme.titleMedium),
            gapSmall,
            BoardFrame(
              child: BoardView(
                position: branch.positions[_ply],
                flipped: branch.blackSide,
                lastMove: last == null ? const {} : {last.from, last.to},
              ),
            ),
            gapMedium,
            StepControls(
              ply: _ply,
              lastPly: branch.moves.length,
              onGoTo: (ply) => setState(() => _ply = ply),
            ),
            Text(
              'Step $_ply of ${branch.moves.length}',
              textAlign: TextAlign.center,
            ),
            gapMedium,
            _ReviewDate(widget.progress, branch.id),
            FilledButton.icon(
              icon: const Icon(Icons.psychology_outlined),
              label: const Text('Test my recall'),
              onPressed: () => _startRecall(context, widget.progress, branch),
            ),
            const Text(
              'Finish a new or due line without restarting. A miss or reveal '
              'means review tomorrow. Clean tests space reviews by 3, 7, 14, '
              'then 30 days. Early tests and retries are practice only.',
            ),
          ],
        ),
      ),
    );
  }
}
