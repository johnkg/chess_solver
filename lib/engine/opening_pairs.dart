import 'pgn.dart';
import 'position.dart';
import 'san.dart';

/// Standard-start completed games, newest first. Group by learner side so
/// playing a move and facing it never count as the same choice.
class OpeningPairs {
  final Map<String, int> totals = {};
  final Map<({String side, String line}), List<PgnGame>> groups = {};

  OpeningPairs(Iterable<PgnGame> games) {
    for (final game in games) {
      if (!const {'1-0', '0-1', '1/2-1/2'}.contains(game.result) ||
          game.moves.length < 2 ||
          (game.white == 'You') == (game.black == 'You') ||
          game.start.toFen() != Position.startFen) {
        continue;
      }
      final side = game.white == 'You' ? 'White' : 'Black';
      final start = game.start;
      final first = game.moves.first;
      final line =
          '1. ${san(start, first)} ${san(start.makeMove(first), game.moves[1])}';
      totals[side] = (totals[side] ?? 0) + 1;
      groups.putIfAbsent((side: side, line: line), () => []).add(game);
    }
  }

  int get eligible => (totals['White'] ?? 0) + (totals['Black'] ?? 0);
  Iterable<MapEntry<({String side, String line}), List<PgnGame>>> get repeats =>
      groups.entries.where((e) => e.value.length >= 2);
}
