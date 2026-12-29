import 'package:flutter/material.dart';

import '../engine/move.dart';
import '../engine/piece.dart';
import '../engine/position.dart';
import '../engine/review.dart';
import '../engine/san.dart';
import 'board_view.dart';
import 'layout.dart';

/// One move on a private copy of a finished game's position.
class MistakeRetry extends StatefulWidget {
  const MistakeRetry({super.key, required this.entry, this.fromPuzzles = false, this.onFirstTry});

  final ReviewEntry entry;
  final bool fromPuzzles;
  final ValueChanged<bool>? onFirstTry;

  @override
  State<MistakeRetry> createState() => _MistakeRetryState();
}

class _MistakeRetryState extends State<MistakeRetry> {
  late final _before = Position.fromFen(widget.entry.fen);
  late final _legal = _before.legalMoves().toList();
  int? _selected;
  Move? _solution;
  bool _attempted = false;

  void _record(bool clean) {
    if (_attempted) return;
    _attempted = true;
    widget.onFirstTry?.call(clean);
  }
  String? _feedback;

  Future<void> _tap(int square) async {
    final choices = _legal.where((m) => m.from == _selected && m.to == square).toList();
    if (choices.isEmpty) {
      setState(() {
        _selected = square != _selected && _legal.any((m) => m.from == square) ? square : null;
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
    final mistake = widget.entry.mistake!;
    final name = san(_before, move);
    final correct = move == mistake.best || mistake.alternatives.contains(move);
    _record(correct);
    setState(() {
      _selected = null;
      if (correct) {
        _solution = move;
        _feedback = 'Solved! $name matches the top engine score.';
      } else {
        _feedback = '$name scored lower. Try again.';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final solution = _solution;
    return Scaffold(
      appBar: AppBar(title: const Text('Retry mistake')),
      body: SafeArea(
        child: ListView(
          padding: screenPadding,
          children: [
            Text('${widget.entry.number} Find a top-scoring move for ${colorName(_before.turn)}.'),
            gapMedium,
            BoardView(
              position: solution == null ? _before : _before.makeMove(solution),
              flipped: _before.turn == black,
              selected: _selected,
              targets: {for (final m in _legal) if (m.from == _selected) m.to},
              lastMove: solution == null ? const {} : {solution.from, solution.to},
              onTap: solution == null ? _tap : null,
            ),
            gapMedium,
            if (_feedback != null) Semantics(liveRegion: true, child: Text(_feedback!)),
            gapSmall,
            if (solution == null)
              TextButton(
                onPressed: () => setState(() {
                  _record(false);
                  _selected = widget.entry.mistake!.best.from;
                  _feedback = 'Try moving the highlighted piece.';
                }),
                child: const Text('Hint'),
              ),
            OutlinedButton(
              onPressed: () => Navigator.pop(context),
              child: Text(widget.fromPuzzles ? 'Back to puzzles' : 'Back to review'),
            ),
          ],
        ),
      ),
    );
  }
}
