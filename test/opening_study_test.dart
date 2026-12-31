import 'package:chess_solver/engine/pgn.dart';
import 'package:chess_solver/ui/board_view.dart';
import 'package:chess_solver/ui/opening_study.dart';
import 'package:chess_solver/ui/progress_screen.dart';
import 'package:chess_solver/ui/progress_store.dart';
import 'package:chess_solver/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Progress studies only matching lines and returns from replay', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final progress = ProgressStore();
    const latest = '[White "Latest"]\n[Black "You"]\n\n1. e4 e5 2. Nf3 Nc6 1-0';
    for (final game in [
      '[Black "You"]\n\n1. e4 e5 1/2-1/2',
      '[Black "You"]\n\n1. e4 e5 2. Bc4 1-0',
      '[Black "You"]\n\n1. e4 e5 2. Nf3 d6 0-1',
      '[White "You"]\n\n1. e4 e5 2. Nc3 1-0',
      '[Black "You"]\n\n1. e4 e5 2. Nc3 *',
      latest,
    ]) {
      await progress.saveGame(game);
    }
    final saved = progress.savedGames;
    final rating = progress.rating;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: ProgressScreen(progress: progress),
      ),
    );
    final openings = find.text('Recurring openings');
    await tester.scrollUntilVisible(
      openings,
      400,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(openings);
    await tester.pumpAndSettle();
    final study = find.text('Study as Black · 1. e4 e5');
    await tester.ensureVisible(study);
    await tester.pumpAndSettle();
    await tester.tap(study);
    await tester.pumpAndSettle();
    BoardView board() => tester.widget<BoardView>(find.byType(BoardView));
    expect(board().flipped, isTrue);
    expect(
      find.text('4 of 4 games followed this line · 1 ended here'),
      findsOneWidget,
    );
    expect(find.text('2 of 4'), findsOneWidget);
    expect(find.text('Nc3'), findsNothing);
    await tester.tap(find.text('Nf3'));
    await tester.pumpAndSettle();
    expect(find.text('Black to move'), findsOneWidget);
    expect(find.text('1 of 2'), findsNWidgets(2));
    final fen = parsePgn(latest).positions[3].toFen();
    expect(board().position.toFen(), fen);
    await tester.tap(find.text('Replay from here'));
    await tester.pumpAndSettle();
    expect(find.text('Latest – You'), findsOneWidget);
    expect(board().position.toFen(), fen);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(board().position.toFen(), fen);
    await tester.tap(find.text('Previous move'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bc4'));
    await tester.pumpAndSettle();
    expect(find.text('No further moves recorded.'), findsOneWidget);
    expect(progress.savedGames, saved);
    expect(progress.rating, rating);
    expect(progress.scheduledGames, isEmpty);
    expect(progress.games, isEmpty);
  });

  testWidgets('study stops at move ten and replay can continue', (
    tester,
  ) async {
    final game = parsePgn(
      '[White "You"]\n\n1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 4. Ba4 Nf6 '
      '5. O-O Be7 6. Re1 b5 7. Bb3 d6 8. c3 O-O 9. h3 Nb8 10. d4 Nbd7 11. c4 1-0',
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: OpeningStudy(games: [game]),
      ),
    );
    for (var i = 2; i < 20; i++) {
      final choice = find.text('1 of 1');
      await tester.scrollUntilVisible(choice, 220);
      await tester.pumpAndSettle();
      await tester.tap(choice);
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('Study covers'), findsOneWidget);
    expect(find.text('c4'), findsNothing);
    await tester.ensureVisible(find.text('Replay from here'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Replay from here'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<BoardView>(find.byType(BoardView)).position.toFen(),
      game.positions[20].toFen(),
    );
  });
}
