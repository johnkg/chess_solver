import 'package:flutter/material.dart';

import '../engine/mistakes.dart';
import '../engine/opponent.dart';
import '../engine/pgn.dart';
import '../engine/piece.dart';
import '../engine/position.dart';
import '../engine/review.dart';
import 'layout.dart';
import 'mistake_retry.dart';

/// Only receives the recent completed Play games tagged with this mistake.
class PersonalPuzzles extends StatefulWidget {
  const PersonalPuzzles({super.key, required this.kind, required this.games});

  final MistakeKind kind;
  final List<String> games;

  @override
  State<PersonalPuzzles> createState() => _PersonalPuzzlesState();
}

class _PersonalPuzzlesState extends State<PersonalPuzzles> {
  final _entries = <ReviewEntry>[];
  final _seen = <String>{};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _findPuzzles();
  }

  Future<void> _findPuzzles() async {
    for (final text in widget.games) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      try {
        final game = parsePgn(text);
        if (!const {'1-0', '0-1', '1/2-1/2'}.contains(game.result)) continue;
        if ((game.white == 'You') == (game.black == 'You')) continue;
        final side = game.white == 'You' ? white : black;
        final positions = game.positions;
        if (!_validLine(positions)) continue;
        for (var i = game.moves.length - 1; i >= 0; i--) {
          final before = positions[i];
          if (before.turn != side || _seen.contains(before.repetitionKey)) continue;
          // Yield between searches. Leaving this page cancels the rest.
          await WidgetsBinding.instance.endOfFrame;
          if (!mounted) return;
          final move = game.moves[i];
          final result = assessMove(before, move);
          final mistake = result.mistake;
          if (mistake == null || mistake.kind != widget.kind || mistake.loss <= 0) continue;
          final entry = reviewMove(before, move, ply: i, mistake: mistake, scores: result.scores);
          _seen.add(before.repetitionKey);
          setState(() => _entries.add(entry));
          break;
        }
      } on FormatException {
        // A saved PGN that no longer parses is not a puzzle.
        continue;
      } on RangeError {
        continue;
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  bool _validLine(List<Position> positions) {
    final seen = <String>[];
    for (final pos in positions.take(positions.length - 1)) {
      for (final side in [white, black]) {
        if (pos.squares.where((p) => p == makePiece(king, side)).length != 1) return false;
      }
      if (pos.isAttacked(pos.kingSquare(1 - pos.turn), pos.turn)) return false;
      if (drawReason(pos, seen: seen) != null) return false;
      seen.add(pos.repetitionKey);
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Puzzles from my games')),
      body: SafeArea(
        child: ListView(
          padding: screenPadding,
          children: [
            const Text('One position per game from up to three recent matching games. '
                'Repeated positions are skipped. Find a top move in the local 3-ply search. '
                'Deeper analysis may differ.'),
            gapMedium,
            for (final (i, entry) in _entries.indexed)
              ListTile(
                title: Text('Puzzle ${i + 1} · ${colorName(Position.fromFen(entry.fen).turn)} to move'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => MistakeRetry(entry: entry, fromPuzzles: true),
                )),
              ),
            if (_loading)
              const LinearProgressIndicator(semanticsLabel: 'Checking saved moves')
            else if (_entries.isEmpty)
              const Text('No suitable position found. Saved moves must identify your side '
                  'and still match this mistake in the engine review.'),
          ],
        ),
      ),
    );
  }
}
