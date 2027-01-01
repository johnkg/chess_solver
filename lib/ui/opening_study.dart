import 'package:flutter/material.dart';

import '../engine/move.dart';
import '../engine/opening_bookmark.dart';
import '../engine/pgn.dart';
import '../engine/piece.dart';
import '../engine/san.dart';
import 'board_view.dart';
import 'game_viewer.dart';
import 'layout.dart';
import 'opening_bookmarks.dart';
import 'progress_store.dart';

/// Games from one validated OpeningPairs group, newest first. Keep the
/// exact move order so a transposition never changes the replay path.
class OpeningStudy extends StatefulWidget {
  const OpeningStudy({super.key, required this.games, this.progress});

  final ProgressStore? progress;

  final List<PgnGame> games;

  @override
  State<OpeningStudy> createState() => _OpeningStudyState();
}

class _OpeningStudyState extends State<OpeningStudy> {
  // Each level holds games that followed every selected move.
  late final _path = [widget.games];

  @override
  Widget build(BuildContext context) {
    final games = _path.last;
    final latest = games.first;
    final ply = _path.length + 1;
    final moves = latest.moves.take(ply).toList();
    var position = latest.start;
    final line = <String>[];
    for (final move in moves) {
      if (position.turn == white) line.add('${position.fullmove}.');
      line.add(san(position, move));
      position = position.makeMove(move);
    }

    final replies = <Move, List<PgnGame>>{};
    var ended = 0;
    for (final game in games) {
      if (game.moves.length == ply) {
        ended++;
      } else {
        replies.putIfAbsent(game.moves[ply], () => []).add(game);
      }
    }
    final limit = ply == 20;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Opening branches'),
        actions: [
          if (widget.progress case final progress?)
            BookmarkAction(
              progress: progress,
              id: OpeningBookmark.keyFor(latest.black == 'You', moves),
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: screenPadding,
          children: [
            Text(
              line.join(' '),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            gapSmall,
            BoardFrame(
              child: BoardView(
                position: position,
                flipped: latest.black == 'You',
                lastMove: {moves.last.from, moves.last.to},
              ),
            ),
            Wrap(
              children: [
                TextButton.icon(
                  onPressed: _path.length == 1
                      ? null
                      : () => setState(() => _path.removeLast()),
                  icon: const Icon(Icons.undo),
                  label: const Text('Previous move'),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.replay),
                  label: const Text('Replay from here'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => GameViewer(game: latest, initialPly: ply),
                    ),
                  ),
                ),
              ],
            ),
            Text(
              '${games.length} of ${widget.games.length} games followed this line · $ended ended here',
            ),
            gapSmall,
            if (replies.isEmpty)
              const Text('No further moves recorded.')
            else if (limit)
              const Text(
                'Study covers the first 10 moves per side. Continue in replay.',
              )
            else ...[
              Text(
                '${colorName(position.turn)} to move',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              for (final branch in replies.entries)
                ListTile(
                  title: Text(san(position, branch.key)),
                  trailing: Text('${branch.value.length} of ${games.length}'),
                  onTap: () => setState(() => _path.add(branch.value)),
                ),
            ],
            gapSmall,
            const Text(
              'Counts show recorded choices in the same move order. Replay opens the latest matching game.',
            ),
          ],
        ),
      ),
    );
  }
}
