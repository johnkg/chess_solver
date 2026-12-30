import 'package:chess_solver/engine/mate_chances.dart';
import 'package:chess_solver/engine/pgn.dart';
import 'package:chess_solver/ui/board_view.dart';
import 'package:chess_solver/ui/progress_store.dart';
import 'package:chess_solver/ui/progress_screen.dart';
import 'package:chess_solver/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const converted = '[Black "You"]\n\n1. f3 e5 2. g4 Qh4# 0-1';
const alternative =
    '[White "Opponent"]\n[Black "You"]\n\n1. f3 e5 2. g4 d5 0-1';
const faced = '[White "You"]\n\n1. f3 e5 2. g4 Qh4# 0-1';

void main() {
  test('checks only learner turns and separates absent evidence from zero', () {
    expect(mateChances(parsePgn(converted))!.chances.single, (
      ply: 3,
      taken: true,
    ));
    expect(mateChances(parsePgn(alternative))!.chances.single, (
      ply: 3,
      taken: false,
    ));
    expect(mateChances(parsePgn(faced))!.chances, isEmpty);
    final white = parsePgn(
      '[White "You"]\n\n1. e4 e5 2. Qh5 Nc6 3. Bc4 Nf6 4. Qxf7# 1-0',
    );
    expect(mateChances(white)!.chances.single, (ply: 6, taken: true));
    for (final pgn in [
      '1. e4 e5 1-0',
      '[Black "You"]\n\n1. e4 1-0',
      '[White "You"]\n\n1. e4 *',
      '[White "You"]\n[Black "You"]\n\n1. e4 e5 0-1',
      '[White "You"]\n[FEN "7k/5K2/8/6Q1/8/8/8/8 w - - 0 1"]\n\n1. Qg7# 1-0',
      '[White "You"]\n\n1. Nf3 Nf6 2. Ng1 Ng8 3. Nf3 Nf6 4. Ng1 Ng8 5. e4 1-0',
    ]) {
      expect(mateChances(parsePgn(pgn)), isNull);
    }
  });

  testWidgets('Progress opens the exact turn before a different move', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final progress = ProgressStore();
    for (final game in [
      converted,
      alternative,
      faced,
      'unreadable',
      '1. e4 e5 0-1',
    ]) {
      await progress.saveGame(game);
    }
    final saved = progress.savedGames;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: ProgressScreen(progress: progress),
      ),
    );
    final button = find.text('Mate-in-one chances');
    await tester.scrollUntilVisible(
      button,
      400,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('3 of 5 saved games included'), findsOneWidget);
    expect(find.text('Mate available in 2 of 3 games'), findsOneWidget);
    expect(find.text('2 of 6 turns had an immediate mate'), findsOneWidget);
    expect(find.text('You played mate on 1 of 2 chances'), findsOneWidget);
    await tester.tap(find.text('Move 2 · Played another move'));
    await tester.pumpAndSettle();
    expect(find.text('Opponent – You'), findsOneWidget);
    expect(
      tester.widget<BoardView>(find.byType(BoardView)).position.toFen(),
      parsePgn(alternative).positions[3].toFen(),
    );
    expect(progress.savedGames, saved);
    expect(progress.games, isEmpty);
    expect(progress.missed, isEmpty);
    expect(progress.scheduledGames, isEmpty);
  });
}
