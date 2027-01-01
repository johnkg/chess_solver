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

class OpeningBookmarks extends StatelessWidget {
  const OpeningBookmarks({super.key, required this.progress});

  final ProgressStore progress;

  @override
  Widget build(BuildContext context) {
    final saved = progress.bookmarks.reversed;
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: Text('Opening bookmarks · ${saved.length}'),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (progress.unreadableBookmarks > 0)
          Text('Skipped invalid lines · ${progress.unreadableBookmarks}'),
        Text(
          saved.isEmpty
              ? 'Open a recurring opening and tap the bookmark on a branch to save it here.'
              : 'Saved lines stay on this device even after a game leaves history.',
        ),
        for (final branch in saved)
          ListTile(
            title: Text(branch.line),
            subtitle: Text(branch.blackSide ? 'As Black' : 'As White'),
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
            FilledButton.icon(
              icon: const Icon(Icons.psychology_outlined),
              label: const Text('Test my recall'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => BookmarkRecall(branch: branch),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
