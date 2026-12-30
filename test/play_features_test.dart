import 'dart:math';

import 'package:chess_solver/engine/mistakes.dart';
import 'package:chess_solver/engine/piece.dart';
import 'package:chess_solver/engine/position.dart';
import 'package:chess_solver/engine/review.dart';
import 'package:chess_solver/ui/board_view.dart';
import 'package:chess_solver/ui/coach_screen.dart';
import 'package:chess_solver/ui/personal_puzzles.dart';
import 'package:chess_solver/ui/play_screen.dart';
import 'package:chess_solver/ui/progress_store.dart';
import 'package:chess_solver/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<ProgressStore> open(WidgetTester tester, {Position? start, DateTime Function()? now}) async {
    tester.view.physicalSize = const Size(390, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final progress = ProgressStore(now: now);
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: PlayScreen(start: start, progress: progress, random: Random(1)),
    ));
    await tester.pumpAndSettle();
    return progress;
  }

  Future<void> move(WidgetTester tester, String from, String to) async {
    final rect = tester.getRect(find.byType(BoardView));
    Offset at(String sq) {
      final s = parseSquare(sq);
      final cell = rect.width / 8;
      return Offset(rect.left + (s % 8 + 0.5) * cell, rect.bottom - (s ~/ 8 + 0.5) * cell);
    }
    await tester.tapAt(at(from));
    await tester.pump();
    await tester.tapAt(at(to));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
  }

  testWidgets('Play retries a missed mate without altering the stalemate', (tester) async {
    final start = Position.fromFen('7k/5K2/8/6Q1/8/8/8/8 w - - 0 1');
    final progress = await open(tester, start: start);
    BoardView board() => tester.widget<BoardView>(find.byType(BoardView).first);
    await move(tester, 'g5', 'g6');
    final finished = board().position.toFen();
    expect(board().position.legalMoves(), isEmpty);
    await tester.tap(find.text('Your move ratings'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1. Qg6  ·  Missed mate'), findsOneWidget);
    expect(find.textContaining('Deeper analysis may differ'), findsOneWidget);
    expect(board().position.toFen(), finished);
    await tester.tap(find.text('Performance by phase'));
    await tester.pumpAndSettle();
    expect(find.textContaining('0/1 matched the top score · 1 mistake'), findsOneWidget);
    await tester.tap(find.text('Performance by phase'));
    await tester.pumpAndSettle();
    final retry = find.textContaining('Retry 1.');
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(board().position.toFen(), start.toFen());
    expect(board().arrows, isEmpty);
    await move(tester, 'g5', 'g6');
    expect(find.textContaining('Try again.'), findsOneWidget);
    expect(board().position.toFen(), start.toFen());
    await move(tester, 'g5', 'g7');
    expect(find.textContaining('Solved!'), findsOneWidget);
    expect(board().position.isCheckmate, isTrue);
    await tester.tap(find.text('Back to review'));
    await tester.pumpAndSettle();
    expect(board().position.toFen(), finished);
    // Qh6# ties Qg7# even though the review arrow shows only one line.
    await tester.tap(retry);
    await tester.pumpAndSettle();
    await move(tester, 'g5', 'h6');
    expect(find.textContaining('Solved!'), findsOneWidget);
    expect(board().position.isCheckmate, isTrue);
    await tester.tap(find.text('Back to review'));
    await tester.pumpAndSettle();
    expect(board().position.toFen(), finished);
    expect(progress.savedGames, isEmpty);
    expect(progress.games, isEmpty);
  });

  testWidgets('Progress groups openings by side and replays the newest example', (tester) async {
    final progress = await open(tester);
    for (final pgn in [
      '[White "You"]\n[Black "Older"]\n\n1. e4 e5 1-0',
      '[Black "You"]\n\n1. e4 e5 0-1',
      '[White "You"]\n\n1. d4 d5 1/2-1/2',
      '1. e4 e5 1-0',
      '[White "You"]\n\n1. e4 e5 *',
      'unreadable',
      '[White "You"]\n[Black "Recent"]\n\n1. e4 e5 0-1',
    ]) {
      await progress.saveGame(pgn);
    }
    final history = progress.savedGames;
    await tester.tap(find.byTooltip('Your progress'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Recurring openings'), 400,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text('4 of 7 saved games included'), findsOneWidget);
    await tester.tap(find.text('Recurring openings'));
    await tester.pumpAndSettle();
    final replay = find.text('2 of 3 games as White · Replay latest');
    await tester.ensureVisible(replay);
    await tester.pumpAndSettle();
    await tester.tap(replay);
    await tester.pumpAndSettle();
    expect(find.text('You – Recent'), findsOneWidget);
    expect(progress.savedGames, history);
    expect(progress.games, isEmpty);
  });

  testWidgets('Copy FEN preserves the flipped position and selection', (tester) async {
    await open(tester);
    final messenger = tester.binding.defaultBinaryMessenger;
    String? copied;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

    BoardView board() => tester.widget<BoardView>(find.byType(BoardView));
    final fen = board().position.toFen();
    await tester.tap(find.byTooltip('Game options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Flip board'));
    await tester.pumpAndSettle();
    final rect = tester.getRect(find.byType(BoardView));
    await tester.tapAt(rect.topLeft + const Offset(3.5, 1.5) * (rect.width / 8));
    await tester.pump();
    await tester.tap(find.byTooltip('Game options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy FEN'));
    await tester.pumpAndSettle();
    expect(copied, fen);
    expect(find.text('Position copied as FEN'), findsOneWidget);
    expect(board().flipped, isTrue);
    expect(board().selected, parseSquare('e2'));
    expect(board().position.toFen(), fen);
  });

  testWidgets('Play flips the board without changing position or selection', (tester) async {
    await open(tester);
    BoardView board() => tester.widget<BoardView>(find.byType(BoardView));
    Future<void> flip() async {
      await tester.tap(find.byTooltip('Game options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Flip board'));
      await tester.pumpAndSettle();
    }

    final fen = board().position.toFen();
    expect(board().flipped, isFalse);
    await flip();
    expect(board().flipped, isTrue);
    final rect = tester.getRect(find.byType(BoardView));
    final cell = rect.width / 8;
    // e2 is fourth from the left and second from the top with Black below.
    await tester.tapAt(rect.topLeft + Offset(3.5 * cell, 1.5 * cell));
    await tester.pump();
    expect(board().selected, parseSquare('e2'));
    await flip();
    expect(board().flipped, isFalse);
    expect(board().selected, parseSquare('e2'));
    expect(board().position.toFen(), fen);
  });

  test('coach prioritizes the checking piece for Black', () {
    final scan = scanAttacks(Position.fromFen('4k3/8/8/8/8/8/8/K3R3 b - - 0 1'));
    expect(scan.text, contains('Check from'));
    expect(scan.arrows.single.from, parseSquare('e1'));
    expect(scan.arrows.single.to, parseSquare('e8'));
  });

  testWidgets('coach previews moves without changing the live board', (tester) async {
    await open(tester);
    await tester.tap(find.text('Coach'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Coach'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start practice'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Spot attacks'));
    await tester.pumpAndSettle();
    expect(find.textContaining('None of your pieces'), findsOneWidget);
    await move(tester, 'e2', 'e4');
    expect(find.text('You tried e4'), findsOneWidget);
    expect(find.textContaining('One possible reply'), findsOneWidget);
    await tester.tap(find.text('Try another move'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Suggest a move'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Best move'), findsOneWidget);
    await tester.tap(find.text('Back to game'));
    await tester.pumpAndSettle();
    final board = tester.widget<BoardView>(find.byType(BoardView));
    expect(board.position.toFen(), Position.start().toFen());
    await tester.tap(find.text('Coach'));
    await tester.pumpAndSettle();
    expect(find.text('Chess coach'), findsOneWidget);
  });

  testWidgets('coach recognizes a stalemate without suggesting a reply', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.dark),
      home: CoachScreen(position: Position.fromFen('k7/8/2K5/1Q6/8/8/8/8 w - - 0 1')),
    ));
    await move(tester, 'b5', 'b6');
    expect(find.textContaining('Stalemate.'), findsOneWidget);
    expect(tester.widget<BoardView>(find.byType(BoardView)).arrows, isEmpty);
  });

  testWidgets('hint: first the piece, then the move', (tester) async {
    await open(tester);
    await tester.tap(find.text('Hint'));
    await tester.pump();
    expect(find.textContaining('look at your'), findsOneWidget);
    expect(find.text('Show move'), findsOneWidget);
    await tester.tap(find.text('Show move'));
    await tester.pump();
    expect(find.textContaining('Best move'), findsOneWidget);
    expect(find.text('Hint'), findsOneWidget);
  });

  testWidgets('take back works with a clock and hands the turn back', (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('New game'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('5 min'));
    await tester.pump();
    await tester.tap(find.text('Start game'));
    await tester.pumpAndSettle();
    await move(tester, 'e2', 'e4');
    expect(find.textContaining('I played'), findsOneWidget);
    await tester.tap(find.text('Take back'));
    await tester.pump();
    expect(find.textContaining('I played'), findsNothing);
    expect(find.text('Your move'), findsOneWidget);
    // Both clock chips are still shown (5:00 or 4:5x, depending on how long the test took).
    expect(find.textContaining(RegExp(r'^[45]:\d\d$')), findsNWidgets(2));
    // Stop the 100 ms ticker started for the clock.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a game with a take-back is practice, not rated', (tester) async {
    final progress = await open(tester);
    await move(tester, 'f2', 'f3');
    await tester.tap(find.text('Take back'));
    await tester.pump();
    await move(tester, 'e2', 'e4');
    await tester.tap(find.text('Resign'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resign').last);
    await tester.pumpAndSettle();
    expect(find.text('You resigned'), findsOneWidget);
    expect(find.textContaining('Practice game'), findsOneWidget);
    expect(progress.games, isEmpty);
  });

  testWidgets('resigning a clean game costs rating', (tester) async {
    final progress = await open(tester);
    await move(tester, 'e2', 'e4');
    await move(tester, 'd2', 'd4');
    await tester.tap(find.text('Game review'));
    await tester.pumpAndSettle();
    expect(find.text('Your move ratings'), findsNothing);
    expect(find.text('Performance by phase'), findsNothing);
    expect(find.text('Training focus'), findsNothing);
    await tester.tap(find.text('Resign'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resign').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Your move ratings'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1. e4  ·  '), findsOneWidget);
    expect(find.textContaining('Not evaluated'), findsNothing);
    await tester.tap(find.text('Performance by phase'));
    await tester.pumpAndSettle();
    expect(find.textContaining('/2 matched the top score'), findsOneWidget);
    expect(find.textContaining('Too few moves'), findsOneWidget);
    expect(find.text('No moves played'), findsNWidgets(2));
    expect(progress.games.length, 1);
    expect(progress.rating, lessThan(1000));
    expect(find.textContaining('Rating'), findsWidgets);
    // The finished game is kept for review later, newest first.
    expect(progress.savedGames, hasLength(1));
    expect(progress.savedGames.first, contains('1. e4'));
    expect(progress.savedGames.first, contains('[White "You"]'));
    await tester.tap(find.text('Training focus'));
    await tester.pumpAndSettle();
    expect(find.text('1 of 1 saved games assessed'), findsOneWidget);
    expect(find.textContaining('Too little evidence'), findsOneWidget);
  });

  testWidgets('personal puzzles reject missing sides, unfinished games and invalid moves', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: PersonalPuzzles(progress: ProgressStore(), kind: MistakeKind.missesMate, games: const [
        '[FEN "7k/5K2/8/6Q1/8/8/8/8 w - - 0 1"]\n\n1. Qg6 1/2-1/2',
        '[White "You"]\n[FEN "7k/5K2/8/6Q1/8/8/8/8 w - - 0 1"]\n\n1. Qg6 *',
        '[White "You"]\n\n1. Qg6 1/2-1/2',
      ]),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('No suitable position'), findsOneWidget);
  });

  testWidgets('recurring misses survive reload and show in finished Play and history', (tester) async {
    var clock = DateTime(2026, 1, 31, 23, 59);
    final progress = await open(tester, now: () => clock);
    final pos = Position.fromFen('7k/5K2/8/6Q1/8/8/8/8 w - - 0 1');
    final played = pos.legalMoves().firstWhere((m) => m.uci == 'g5g6');
    final result = assessMove(pos, played);
    final miss = reviewMove(pos, played, ply: 0, mistake: result.mistake, scores: result.scores);
    const legacy = '1. d4 d5 1/2-1/2';
    await progress.saveGame(legacy);
    for (final day in [1, 1, 2]) {
      await progress.saveGame(
        '[Date "2026.01.0$day"]\n[White "You"]\n[SetUp "1"]\n[FEN "${pos.toFen()}"]\n\n1. Qg6 1/2-1/2',
        entries: [miss, miss],
      );
    }
    expect(progress.reviewedGames, 2);
    expect(progress.gamesWith(MistakeKind.missesMate), 2);
    await move(tester, 'e2', 'e4');
    await tester.tap(find.text('Resign'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resign').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Training focus'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 of 3 games · Missed mate'), findsOneWidget);
    final history = progress.savedGames;
    await tester.tap(find.text('Practice from my games'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Puzzle 1 · White'), findsOneWidget);
    expect(find.textContaining('Puzzle 2'), findsNothing);
    expect(find.text('New · Due now'), findsOneWidget);
    await tester.tap(find.textContaining('Puzzle 1 · White'));
    await tester.pumpAndSettle();
    expect(tester.widget<BoardView>(find.byType(BoardView)).position.toFen(), pos.toFen());
    await move(tester, 'g5', 'g6');
    expect(find.textContaining('Try again.'), findsOneWidget);
    await move(tester, 'g5', 'h6');
    expect(find.textContaining('Solved!'), findsOneWidget);
    await tester.tap(find.text('Back to puzzles'));
    await tester.pumpAndSettle();
    expect(find.text('Upcoming · Tomorrow'), findsOneWidget);
    expect(progress.personalCard(pos.repetitionKey)?.box, 0);
    expect(progress.srsCards, isEmpty);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Personal puzzles reviewed today · 1'), findsOneWidget);
    await tester.tap(find.text('Last 7 days'));
    await tester.pumpAndSettle();
    expect(find.text('Recorded review streak · 1 day'), findsOneWidget);
    expect(find.text('2026-01-31 · 1'), findsOneWidget);
    expect(find.text('2026-01-30 · Untracked'), findsOneWidget);
    expect(find.text('Distinct positions · 1'), findsOneWidget);
    expect(find.textContaining('Revisited on separate days'), findsNothing);
    await tester.tap(find.text('Set weekly goal ▾'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2 days'));
    await tester.pumpAndSettle();
    expect(find.text('1 of 2 active days'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(progress.savedGames, history);
    expect(progress.games, hasLength(1));
    clock = DateTime(2026, 2, 1);
    final restored = ProgressStore(now: () => clock);
    await restored.load();
    expect(restored.savedGames, progress.savedGames);
    expect(restored.personalDue, 1);
    expect(restored.goalDays, 2);
    expect(restored.gamesWith(MistakeKind.missesMate), 2);
    await tester.tap(find.byTooltip('Your progress'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Training focus'), 500,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Training focus'));
    await tester.pumpAndSettle();
    expect(find.text('3 of 4 saved games assessed'), findsOneWidget);
    expect(find.textContaining('2 of 3 games · Missed mate'), findsOneWidget);
    expect(restored.puzzleSources(MistakeKind.missesMate), hasLength(2));
    expect(find.text('Personal puzzles reviewed today · 0'), findsOneWidget);
    final scheduled = find.text('Personal reviews · 1 due · 0 upcoming');
    await tester.ensureVisible(scheduled);
    await tester.pumpAndSettle();
    await tester.tap(scheduled);
    await tester.pumpAndSettle();
    expect(find.textContaining('Puzzle 1 · White'), findsOneWidget);
    expect(progress.savedGames, history);
    expect(find.text('Due now'), findsOneWidget);
    await tester.tap(find.textContaining('Puzzle 1 · White'));
    await tester.pumpAndSettle();
    await move(tester, 'g5', 'g7');
    await tester.tap(find.text('Back to puzzles'));
    await tester.pumpAndSettle();
    expect(find.text('Upcoming · In 3 days'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Personal puzzles reviewed today · 1'), findsOneWidget);
    await tester.ensureVisible(find.text('Last 7 days'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Last 7 days'));
    await tester.pumpAndSettle();
    expect(find.text('Recorded review streak · 2 days'), findsOneWidget);
    expect(find.text('2026-02-01 · 1'), findsOneWidget);
    expect(find.text('2026-01-31 · 1'), findsOneWidget);
    expect(find.text('2 reviews recorded · 2 of 7 days tracked'), findsOneWidget);
    expect(find.text('2 of 2 active days · Goal met'), findsOneWidget);
    expect(find.text('Distinct positions · 1'), findsOneWidget);
    expect(find.text('Revisited on separate days · 1'), findsOneWidget);
    await tester.tap(find.text('Edit weekly goal ▾'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Off'));
    await tester.pumpAndSettle();
    expect(find.text('Set weekly goal ▾'), findsOneWidget);
    expect(progress.personalReviewStreak, 2);
    expect(progress.savedGames, history);
    await restored.reset();
    await restored.load();
    expect(restored.scheduledGames, isEmpty);
    expect(restored.reviewedGames, 0);
    expect(restored.savedGames, isEmpty);
  });
}
