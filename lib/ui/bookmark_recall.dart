import 'package:flutter/material.dart';

import '../engine/move.dart';
import '../engine/opening_bookmark.dart';
import '../engine/piece.dart';
import '../engine/san.dart';
import 'board_view.dart';
import 'layout.dart';

/// A session only reads the validated bookmark. Each question is anchored
/// to its original position, even when retrying nonconsecutive turns.
class BookmarkRecall extends StatefulWidget {
  const BookmarkRecall({super.key, required this.branch, this.onReview});

  final OpeningBookmark branch;
  final Future<bool> Function(bool clean)? onReview;

  @override
  State<BookmarkRecall> createState() => _BookmarkRecallState();
}

class _BookmarkRecallState extends State<BookmarkRecall> {
  OpeningBookmark get _branch => widget.branch;
  late final _all = [
    for (var i = 0; i < _branch.moves.length; i++)
      if (_branch.positions[i].turn == (_branch.blackSide ? black : white)) i,
  ];
  late List<int> _turns = _all;
  final _retry = <int>{};
  bool _firstRun = true;
  int _index = 0;
  int? _selected;
  String? _message;
  bool get _done => _index == _turns.length;
  int get _ply {
    if (!_done) return _turns[_index];
    return identical(_turns, _all) ? _branch.moves.length : _turns.last + 1;
  }

  void _start(List<int> turns) {
    setState(() {
      _firstRun = false;
      _turns = turns;
      _retry.clear();
      _selected = null;
      _message = null;
      _index = 0;
    });
  }

  void _reveal() {
    setState(() {
      _retry.add(_ply);
      _selected = null;
      _message =
          'Saved move · ${san(_branch.positions[_ply], _branch.moves[_ply])}. Play it to continue.';
    });
  }

  Future<void> _tap(int square) async {
    if (_done) return;
    final pos = _branch.positions[_ply];
    final legal = pos.legalMoves();
    final choices = legal
        .where((m) => m.from == _selected && m.to == square)
        .toList();
    if (choices.isEmpty) {
      setState(() {
        _selected = _selected != square && legal.any((m) => m.from == square)
            ? square
            : null;
      });
      return;
    }
    final move = choices.length == 1
        ? choices.single
        : await showDialog<Move>(
            context: context,
            builder: (context) => SimpleDialog(
              title: const Text('Promote to'),
              children: [
                for (final m in choices)
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(context, m),
                    child: Text(pieceName(m.promotion)),
                  ),
              ],
            ),
          );
    if (!mounted || move == null) return;
    setState(() {
      _selected = null;
      if (move != _branch.moves[_ply]) {
        _retry.add(_ply);
        _message =
            '${san(pos, move)} is legal. Your saved line uses a different move. Try again.';
        return;
      }
      _message = 'Matched ${san(pos, move)}.';
      _index++;
    });
    final review = widget.onReview;
    if (_done && _firstRun && review != null) {
      final saved = await review(_retry.isEmpty);
      if (!saved && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save the review date.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pos = _branch.positions[_ply];
    final last = _ply == 0 ? null : _branch.moves[_ply - 1];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Recall saved moves'),
        actions: [
          if (widget.onReview != null)
            IconButton(
              tooltip: 'How opening reviews work',
              icon: const Icon(Icons.help_outline),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (context) => AlertDialog(
                  scrollable: true,
                  title: const Text('How opening reviews work'),
                  content: const Text(
                    'New lines have no date. Due lines are ready today or overdue. '
                    'Finish a new or due saved line without restarting to set its next date.\n\n'
                    'Match every move on your first try to review in 3 days, '
                    'then 7, 14 and 30 days on later clean reviews. '
                    'A reveal or a different legal move resets the interval to one day.\n\n'
                    'Early practice, retries and restarts leave dates unchanged. '
                    'The score measures how well you remember your saved moves.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Close'),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: screenPadding,
          children: [
            Text(
              _done
                  ? '${_turns.length - _retry.length} of ${_turns.length} recalled on the first try'
                  : '${colorName(pos.turn)} to move · ${_index + 1} of ${_turns.length}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            gapSmall,
            BoardFrame(
              child: BoardView(
                position: pos,
                flipped: _branch.blackSide,
                lastMove: last == null ? const {} : {last.from, last.to},
                selected: _selected,
                targets: {
                  if (_selected != null)
                    for (final m in pos.legalMoves())
                      if (m.from == _selected) m.to,
                },
                onTap: _done ? null : _tap,
              ),
            ),
            gapSmall,
            if (_message != null)
              Semantics(liveRegion: true, child: Text(_message!)),
            if (_done) Text(_branch.line),
            Wrap(
              spacing: 8,
              children: [
                if (!_done)
                  TextButton(
                    onPressed: _reveal,
                    child: const Text('Reveal move'),
                  ),
                if (_done && _retry.isNotEmpty)
                  FilledButton(
                    onPressed: () => _start(_retry.toList()),
                    child: Text('Retry missed (${_retry.length})'),
                  ),
                OutlinedButton(
                  onPressed: () => _start(_all),
                  child: const Text('Restart full line'),
                ),
              ],
            ),
            gapSmall,
            const Text(
              'Play your side from memory. The other side follows the bookmark. '
              'A reveal or a different legal move adds that turn to retry. This session checks recall only.',
            ),
          ],
        ),
      ),
    );
  }
}
