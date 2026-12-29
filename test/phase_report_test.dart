import 'package:chess_solver/engine/mistakes.dart';
import 'package:chess_solver/engine/position.dart';
import 'package:chess_solver/engine/review.dart';
import 'package:chess_solver/engine/search.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('endgame takes priority and move ten includes Black', () {
    Position at(String rank, int move) => Position.fromFen(
      '4k3/8/8/8/8/8/8/$rank b - - 0 $move',
    );
    expect(phaseOf(at('RNBQK3', 1)), GamePhase.end);
    expect(phaseOf(at('RNBQKB2', 10)), GamePhase.opening);
    expect(phaseOf(at('RNBQKB2', 11)), GamePhase.middle);
  });

  test('only comparable scores count toward the five-move minimum', () {
    ReviewEntry entry(MoveScores? scores) => ReviewEntry(
      ply: 0,
      number: '1.',
      san: 'e4',
      fen: Position.start().toFen(),
      scores: scores,
      mistake: null,
      missedKey: null,
    );
    final entries = [entry(null), entry((best: -mateScore + 2, played: -mateScore + 2))];
    String report() => phaseReports(entries)[GamePhase.opening]!.summary;
    expect(report(), 'No comparable ratings');
    entries.addAll(List.filled(4, entry((best: -10, played: -10))));
    expect(report(), contains('Too few'));
    entries.add(entry((best: 10, played: 5)));
    expect(report(), contains('80% matched'));
    expect(report(), contains('2 excluded'));
  });
}
