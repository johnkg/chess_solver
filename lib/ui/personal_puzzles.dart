import 'package:flutter/material.dart';

import '../engine/mistakes.dart';
import '../engine/opponent.dart';
import '../engine/pgn.dart';
import '../engine/piece.dart';
import '../engine/position.dart';
import '../engine/review.dart';
import 'layout.dart';
import 'mistake_retry.dart';
import 'progress_store.dart';

/// Only receives the recent completed Play games tagged with this mistake.
class PersonalPuzzles extends StatefulWidget {
  const PersonalPuzzles({super.key, this.kind, required this.games, required this.progress});

  final MistakeKind? kind;
  final ProgressStore progress;
  final List<String> games;

  @override
  State<PersonalPuzzles> createState() => _PersonalPuzzlesState();
}

class _PersonalPuzzlesState extends State<PersonalPuzzles> {
  final _entries = <ReviewEntry>[];
  final _sources = <String, String>{};
  bool get _scheduled => widget.kind == null;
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
          if (before.turn != side || _sources.containsKey(before.repetitionKey)) continue;
          if (_scheduled && !widget.progress.scheduledIn(before.repetitionKey, text)) continue;
          // Yield between searches. Leaving this page cancels the rest.
          await WidgetsBinding.instance.endOfFrame;
          if (!mounted) return;
          final move = game.moves[i];
          final result = assessMove(before, move);
          final mistake = result.mistake;
          if (mistake == null || (!_scheduled && mistake.kind != widget.kind) || mistake.loss <= 0) continue;
          final entry = reviewMove(before, move, ply: i, mistake: mistake, scores: result.scores);
          _sources[before.repetitionKey] = text;
          setState(() => _entries.add(entry));
          if (!_scheduled) break;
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

  String _id(ReviewEntry entry) => Position.fromFen(entry.fen).repetitionKey;

  int _due(ReviewEntry entry) => widget.progress.personalCard(_id(entry))?.due ?? widget.progress.today;

  String _status(ReviewEntry entry) {
    if (widget.progress.personalCard(_id(entry)) == null) return 'New · Due now';
    final days = _due(entry) - widget.progress.today;
    if (days <= 0) return 'Due now';
    return days == 1 ? 'Upcoming · Tomorrow' : 'Upcoming · In $days days';
  }

  Future<void> _open(ReviewEntry entry) async {
    final id = _id(entry);
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => MistakeRetry(
        entry: entry,
        fromPuzzles: true,
        onFirstTry: (clean) => widget.progress.reviewPersonal(id, _sources[id]!, clean: clean),
      ),
    ));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final entries = [..._entries];
    if (_scheduled) entries.sort((a, b) => _due(a).compareTo(_due(b)));
    return Scaffold(
      appBar: AppBar(title: const Text('Puzzles from my games')),
      body: SafeArea(
        child: ListView(
          padding: screenPadding,
          children: [
            if (!_scheduled)
              const Text('One position per game from up to three recent matching games. '
                'Repeated positions are skipped. Find a top move in the local 3-ply search. '
                'Deeper analysis may differ.'),
            gapMedium,
            const Text('New or due puzzles: a miss or hint means tomorrow. A clean first try '
                'schedules 3, 7, 14, then 30 days, repeating at 30. Early practice and retries '
                'do not change dates. Reviews stay while the source game is saved.'),
            gapMedium,
            for (final (i, entry) in entries.indexed)
              ListTile(
                title: Text('Puzzle ${i + 1} · ${colorName(Position.fromFen(entry.fen).turn)} to move'),
                trailing: const Icon(Icons.chevron_right),
                subtitle: Text(_status(entry)),
                onTap: () => _open(entry),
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
