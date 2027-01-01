import 'move.dart';
import 'opponent.dart';
import 'piece.dart';
import 'position.dart';
import 'san.dart';

/// One exact line, independent of the saved game and any player metadata.
class OpeningBookmark {
  OpeningBookmark._(
    this.id,
    this.blackSide,
    this.moves,
    this.positions,
    this.line,
  );

  final String id;
  final bool blackSide;
  final List<Move> moves;
  final List<Position> positions;
  final String line;

  static String keyFor(bool blackSide, Iterable<Move> moves) =>
      [blackSide ? 'b' : 'w', ...moves.map((m) => m.uci)].join(' ');

  static OpeningBookmark? decode(String id) {
    // Side plus 20 plies, each with a separator and up to five UCI characters.
    if (id.length > 1 + 20 * 6) return null;
    final parts = id.split(' ');
    if (parts.length < 3 ||
        parts.length > 21 ||
        !const {'b', 'w'}.contains(parts.first)) {
      return null;
    }
    final positions = [Position.start()];
    final moves = <Move>[];
    final notation = <String>[];
    final seen = <String>[];
    for (final code in parts.skip(1)) {
      final pos = positions.last;
      if (drawReason(pos, seen: seen) != null) return null;
      final move = pos.legalMoves().where((m) => m.uci == code).firstOrNull;
      if (move == null) return null;
      if (pos.turn == white) notation.add('${pos.fullmove}.');
      notation.add(san(pos, move));
      seen.add(pos.repetitionKey);
      moves.add(move);
      positions.add(pos.makeMove(move));
    }
    return OpeningBookmark._(
      id,
      parts.first == 'b',
      List.unmodifiable(moves),
      List.unmodifiable(positions),
      notation.join(' '),
    );
  }
}
