import 'opponent.dart';
import 'pgn.dart';
import 'piece.dart';
import 'position.dart';

typedef MateChance = ({int ply, bool taken});

/// Null means the game cannot supply evidence, distinct from zero chances.
/// Use legal checkmates rather than a search score or the eventual result.
({int turns, List<MateChance> chances})? mateChances(PgnGame game) {
  if (!const {'1-0', '0-1', '1/2-1/2'}.contains(game.result) ||
      (game.white == 'You') == (game.black == 'You') ||
      game.start.toFen() != Position.startFen) {
    return null;
  }
  final player = game.white == 'You' ? white : black;
  final seen = <String>[];
  final chances = <MateChance>[];
  var turns = 0;
  var pos = game.start;
  for (final (ply, move) in game.moves.indexed) {
    if (drawReason(pos, seen: seen) != null) return null;
    seen.add(pos.repetitionKey);
    final next = pos.makeMove(move);
    if (pos.turn == player) {
      turns++;
      final taken = next.isCheckmate;
      if (taken || pos.legalMoves().any((m) => pos.makeMove(m).isCheckmate)) {
        chances.add((ply: ply, taken: taken));
      }
    }
    pos = next;
  }
  if (turns == 0) return null;
  return (turns: turns, chances: chances);
}
