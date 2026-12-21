import 'package:flutter/material.dart';

import '../engine/attacks.dart';
import '../engine/mistakes.dart';
import '../engine/move.dart';
import '../engine/piece.dart';
import '../engine/position.dart';
import '../engine/san.dart';
import '../engine/search.dart';
import 'analysis.dart';
import 'board_controller.dart';
import 'board_view.dart';
import 'layout.dart';
import 'widgets.dart';

/// Highlight attacks, not necessarily legal captures (an attacker can be pinned).
Analysis scanAttacks(Position position) {
  final board = position.squares;
  final side = position.turn;
  final arrows = <BoardArrow>[];
  final notes = <String>[];
  String describe(int square) =>
      '${pieceName(pieceType(board[square]))} on ${squareName(square)}';

  for (var square = 0; square < 64; square++) {
    if (board[square] == empty || pieceColor(board[square]) != side) continue;
    final attackers = attackersOf(position, square, 1 - side);
    if (attackers.isEmpty) continue;
    final isKing = pieceType(board[square]) == king;
    if (position.inCheck && !isKing) continue;
    for (final from in attackers) {
      arrows.add(BoardArrow(from, square, color: const Color(0xDDBD3824)));
    }
    final sources = attackers.map(describe).join(' and ');
    final defended = attackersOf(position, square, side).isNotEmpty;
    notes.add(
      isKing
          ? 'Check from the $sources. Your move must get your king out of check.'
          : 'Your ${describe(square)} is attacked by the $sources. '
                '${defended ? "Check whether a trade helps you." : "Can you move it or add a defender?"}',
    );
  }
  return Analysis(
    fen: position.toFen(),
    arrows: arrows,
    text: notes.isEmpty
        ? 'None of your pieces are under attack. Look for a check, a capture or a way to improve your least active piece.'
        : notes.join('\n\n'),
  );
}

Analysis _tryMove(Position position, Move move) {
  final after = position.makeMove(move);
  if (after.legalMoves().isEmpty) {
    return Analysis(
      fen: after.toFen(),
      text: after.inCheck
          ? 'Checkmate! The king is in check with no legal escape.'
          : 'Stalemate. Your opponent has no legal move and is not in check. The game ends in a draw.',
    );
  }
  final mistake = explainMistake(position, move);
  final verdict = critiqueWith(position, move, mistake);
  final reply = mistake?.reply ?? bestMove(after, 2)!.move;
  final continuation = mistake?.reply == null
      ? 'One possible reply is ${san(after, reply)}. How would you respond?'
      : 'Try another move and see if you can prevent that reply.';
  return Analysis(
    fen: after.toFen(),
    text: '${verdict.text}\n\n$continuation',
    arrows: [
      BoardArrow(reply.from, reply.to, color: const Color(0xDDBD3824)),
    ],
  );
}

/// A private board for rehearsing one candidate move at a time.
class CoachScreen extends StatefulWidget {
  const CoachScreen({super.key, required this.position});
  final Position position;

  @override
  State<CoachScreen> createState() => _CoachScreenState();
}

class _CoachScreenState extends State<CoachScreen> {
  late final _board = BoardController(widget.position);
  Analysis? _answer;
  bool _busy = false;

  @override
  void dispose() {
    _board.dispose();
    super.dispose();
  }

  Future<void> _analyse(Move? move) async {
    setState(() {
      _busy = true;
      _answer = null;
      if (move == null) _board.setPosition(widget.position);
    });
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final answer = move == null
        ? analysePosition(widget.position)
        : _tryMove(widget.position, move);
    setState(() {
      _busy = false;
      _answer = answer;
    });
  }

  void _tap(int square) {
    final move = _board.tap(square);
    if (move != null) {
      _analyse(move);
    } else {
      setState(() => _answer = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tried = _board.lastMove;
    return Scaffold(
      appBar: AppBar(title: const Text('Chess coach')),
      body: SafeArea(
        child: BoardFrame(
          child: ListView(
            padding: screenPadding,
            children: [
              BoardView(
                position: _board.position,
                flipped: widget.position.turn == black,
                selected: _board.selected,
                targets: _board.targets,
                lastMove: _board.lastMoveSquares,
                arrows: _answer?.arrows ?? const [],
                onTap: _busy || tried != null ? null : _tap,
              ),
              gapMedium,
              CoachCard(
                title: tried == null
                    ? 'Try a move'
                    : 'You tried ${san(widget.position, tried)}',
                text: _busy ? 'Thinking…' : _answer?.text ?? 'Tap a piece and its destination. I’ll check your idea without changing the game.',
              ),
              gapMedium,
              Wrap(
                alignment: WrapAlignment.center,
                spacing: wrapSpacing,
                runSpacing: wrapSpacing,
                children: [
                  if (tried != null)
                    FilledButton.icon(
                      icon: const Icon(Icons.undo),
                      label: const Text('Try another move'),
                      onPressed: _busy
                          ? null
                          : () => setState(() {
                              _board.undo();
                              _answer = null;
                            }),
                    )
                  else
                    OutlinedButton.icon(
                      icon: const Icon(Icons.shield_outlined),
                      label: const Text('Spot attacks'),
                      onPressed: _busy
                          ? null
                          : () => setState(() {
                              _board.setPosition(widget.position);
                              _answer = scanAttacks(widget.position);
                            }),
                    ),
                  FilledButton.icon(
                    icon: const Icon(Icons.lightbulb_outline),
                    label: const Text('Suggest a move'),
                    onPressed: _busy ? null : () => _analyse(null),
                  ),
                ],
              ),
              gapSmall,
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Back to game'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
