import 'package:chess_solver/engine/mistakes.dart';
import 'package:chess_solver/engine/position.dart';
import 'package:chess_solver/engine/review.dart';
import 'package:chess_solver/engine/search.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('normal loss uses the mover perspective and the exact mistake threshold', () {
    expect(moveClassification(null), 'Not evaluated');
    expect(moveClassification((best: -200, played: -200)), 'Best');
    expect(moveClassification((best: -200, played: -349)), 'Within margin · 149 cp loss');
    expect(moveClassification((best: -200, played: -350)), 'Mistake · 150 cp loss');
  });

  test('mate distances are never pawn losses', () {
    const win = mateScore - 1;
    const loss = -mateScore + 2;
    expect(moveClassification((best: win, played: win - 2)), 'Forces mate in more moves');
    expect(moveClassification((best: loss, played: loss)), 'Mate unavoidable');
    expect(moveClassification((best: 0, played: loss)), 'Allows mate');
    expect(moveClassification((best: win, played: loss)), 'Missed mate · Allows mate');
  });

  test('Black gets a positive mate score and a draw misses that mate', () {
    final pos = Position.fromFen('8/8/8/8/6q1/8/5k2/7K b - - 0 1');
    final moves = pos.legalMoves();
    final mate = assessMove(pos, moves.firstWhere((m) => m.uci == 'g4g2'));
    expect(mate.scores.played, mateScore - 1);
    expect(moveClassification(mate.scores), 'Best · Forces mate');
    expect(mate.mistake, isNull);
    final draw = assessMove(pos, moves.firstWhere((m) => m.uci == 'g4g3'));
    expect(draw.scores.played, 0);
    expect(moveClassification(draw.scores), 'Missed mate');
    expect(draw.mistake?.kind, MistakeKind.missesMate);
  });
}
