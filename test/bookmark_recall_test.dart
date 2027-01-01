import 'package:chess_solver/engine/opening_bookmark.dart';
import 'package:chess_solver/engine/piece.dart';
import 'package:chess_solver/ui/board_view.dart';
import 'package:chess_solver/ui/bookmark_recall.dart';
import 'package:chess_solver/ui/progress_screen.dart';
import 'package:chess_solver/ui/progress_store.dart';
import 'package:chess_solver/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  BoardView board(WidgetTester tester) =>
      tester.widget<BoardView>(find.byType(BoardView));

  Future<void> move(WidgetTester tester, String uci) async {
    final rect = tester.getRect(find.byType(BoardView));
    final size = rect.width / 8;
    for (final start in [0, 2]) {
      final sq = parseSquare(uci.substring(start, start + 2));
      final index = board(tester).flipped ? 63 - sq : sq;
      await tester.tapAt(
        rect.topLeft +
            Offset((index % 8 + 0.5) * size, (7.5 - index ~/ 8) * size),
      );
      await tester.pumpAndSettle();
    }
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.pumpAndSettle();
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  Future<void> show(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(390, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: buildTheme(Brightness.light), home: home),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Progress tests a restored Black line and only saves its review date',
    (tester) async {
      const id = 'b e2e4 e7e5 g1f3 b8c6 f1b5';
      SharedPreferences.setMockInitialValues({
        'opening_bookmarks_v1': <String>[id, 'broken', id],
      });
      final store = ProgressStore(now: () => DateTime(2026, 12, 31));
      await store.load();
      const game = '1. e4 e5 1-0';
      await store.saveGame(game);
      await store.reviewPersonal('sample', game, clean: true);
      final prefs = await SharedPreferences.getInstance();
      Map<String, Object?> snapshot() => {
        for (final key in prefs.getKeys())
          if (key != 'opening_reviews_v1') key: prefs.get(key),
      };
      final before = snapshot();
      final branch = store.bookmarks.single;
      await show(tester, ProgressScreen(progress: store));
      await tester.scrollUntilVisible(
        find.text('Opening bookmarks · 1'),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('0 due · 1 new · 0 upcoming'), findsOneWidget);
      await tap(tester, 'Opening bookmarks · 1');
      expect(find.text('Skipped invalid lines · 1'), findsOneWidget);
      expect(find.text('Unscheduled'), findsOneWidget);
      expect(find.textContaining('No recorded results yet'), findsOneWidget);
      await tap(tester, branch.line);
      await tap(tester, 'Test my recall');
      expect(find.text(branch.line), findsNothing);
      expect(board(tester).flipped, isTrue);
      expect(board(tester).position.toFen(), branch.positions[1].toFen());
      await move(tester, 'c7c5');
      expect(find.textContaining('different move'), findsOneWidget);
      expect(board(tester).position.toFen(), branch.positions[1].toFen());
      await move(tester, 'e7e5');
      expect(board(tester).position.toFen(), branch.positions[3].toFen());
      await move(tester, 'b8c6');
      expect(find.text('1 of 2 recalled on the first try'), findsOneWidget);
      expect(board(tester).position.toFen(), branch.positions.last.toFen());
      await tap(tester, 'Retry missed (1)');
      expect(board(tester).position.toFen(), branch.positions[1].toFen());
      await move(tester, 'e7e5');
      expect(find.text('1 of 1 recalled on the first try'), findsOneWidget);
      expect(board(tester).position.toFen(), branch.positions[2].toFen());
      await tap(tester, 'Restart full line');
      expect(find.text('Black to move · 1 of 2'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Opening line'), findsOneWidget);
      expect(find.text('Review tomorrow'), findsOneWidget);
      final restored = ProgressStore(now: () => DateTime(2027, 1, 1));
      await restored.load();
      expect(restored.openingDue(id), restored.today);
      expect(restored.lastOpeningClean(id), isFalse);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('0 due · 0 new · 1 upcoming'), findsOneWidget);
      expect(snapshot(), before);
      expect(store.bookmarks.single.id, id);
    },
  );

  testWidgets('Progress counts overdue and due lines once per saved side', (
    tester,
  ) async {
    const white = 'w e2e4 e7e5';
    const black = 'b e2e4 e7e5';
    const later = 'w d2d4 d7d5';
    final store = ProgressStore(now: () => DateTime(2027, 1, 1));
    final day = store.today;
    SharedPreferences.setMockInitialValues({
      'opening_bookmarks_v1': <String>[
        black, white, white, later, 'broken', 'w c2c4 e7e5',
      ],
      'opening_reviews_v1': <String>[
        '$white:0:$day',
        '$black:1:${day - 1}',
        '$later:1:${day + 1}',
        'b d2d4 d7d5:0:$day',
      ],
    });
    await store.load();
    await show(tester, ProgressScreen(progress: store));
    await tester.scrollUntilVisible(
      find.text('Opening bookmarks · 4'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('2 due · 1 new · 1 upcoming'), findsOneWidget);
    await tap(tester, 'Opening bookmarks · 4');
    expect(find.textContaining('2 of 3 reviewed lines'), findsOneWidget);
    expect(
      find.text('1 new line has no recorded result. It counts as neither a miss nor a success.'),
      findsOneWidget,
    );
    expect(store.lastOpeningClean('w c2c4 e7e5'), isNull);

    Future<void> back() async {
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
    }

    await tap(tester, 'Review oldest due line');
    expect(board(tester).flipped, isTrue);
    await tester.tap(find.byTooltip('How opening reviews work'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ready today or overdue'), findsOneWidget);
    expect(find.textContaining('resets the interval to one day'), findsOneWidget);
    await tap(tester, 'Close');
    expect(find.text('Black to move · 1 of 1'), findsOneWidget);
    expect(store.openingDue(black), day - 1);
    await back();
    expect(store.openingDue(black), day - 1);
    await tap(tester, 'Review oldest due line');
    await move(tester, 'e7e5');
    await back();
    expect(store.openingDue(black), day + 7);

    await tap(tester, 'Review oldest due line');
    expect(board(tester).flipped, isFalse);
    await move(tester, 'e2e4');
    await back();
    expect(store.openingDue(white), day + 3);

    await tap(tester, 'Test a new line');
    await move(tester, 'c2c4');
    await back();
    expect(find.text('0 due · 0 new · 4 upcoming'), findsOneWidget);
    expect(find.text('Review oldest due line'), findsNothing);
    expect(find.text('Test a new line'), findsNothing);
    expect(store.openingDue(later), day + 1);
    expect(find.textContaining('4 of 4 reviewed lines'), findsOneWidget);
    expect(find.textContaining('no recorded result'), findsNothing);
  });

  testWidgets('reveals and repeated attempts count once per saved position', (
    tester,
  ) async {
    final branch = OpeningBookmark.decode('w e2e4 e7e5 g1f3 b8c6 f1b5')!;
    final results = <bool>[];
    await show(tester, BookmarkRecall(branch: branch, onReview: (clean) async {
      results.add(clean);
      return true;
    }));
    await tap(tester, 'Reveal move');
    expect(find.textContaining('Saved move · e4'), findsOneWidget);
    await move(tester, 'd2d4');
    await move(tester, 'e2e4');
    await move(tester, 'g1f3');
    await tap(tester, 'Reveal move');
    await move(tester, 'f1b5');
    expect(find.text('1 of 3 recalled on the first try'), findsOneWidget);
    await tap(tester, 'Retry missed (2)');
    await move(tester, 'e2e4');
    expect(board(tester).position.toFen(), branch.positions[4].toFen());
    await move(tester, 'f1b5');
    expect(find.text('2 of 2 recalled on the first try'), findsOneWidget);
    await tap(tester, 'Restart full line');
    await move(tester, 'e2e4');
    await move(tester, 'g1f3');
    await move(tester, 'f1b5');
    expect(results, [false]);
  });

  test('opening dates survive reload, ignore early tests and reset on misses', () async {
    const id = 'w e2e4 e7e5';
    SharedPreferences.setMockInitialValues({
      'opening_bookmarks_v1': <String>[id],
      'opening_reviews_v1': <String>['$id:99:321', 'broken'],
    });
    var date = DateTime(2028, 2, 27, 23, 59);
    final store = ProgressStore(now: () => date);
    await store.load();
    expect(store.openingDue(id), isNull);
    await store.reviewOpening(id, clean: true);
    await store.reviewOpening(id, clean: false);
    date = DateTime(2028, 3, 1);
    final restored = ProgressStore(now: () => date);
    await restored.load();
    expect(restored.openingDue(id), restored.today);
    await restored.reviewOpening(id, clean: true);
    expect(restored.openingDue(id), restored.today + 7);
    date = DateTime(2028, 3, 9);
    await restored.reviewOpening(id, clean: false);
    expect(restored.openingDue(id), restored.today + 1);
    await restored.setBookmark(id, saved: false);
    await restored.setBookmark(id, saved: true);
    await store.load();
    expect(store.openingDue(id), isNull);
  });

  testWidgets('the stored promotion piece must match', (tester) async {
    final branch = OpeningBookmark.decode(
      'w a2a4 h7h5 a4a5 h5h4 a5a6 h4h3 a6b7 h3g2 b7a8n',
    )!;
    await show(tester, BookmarkRecall(branch: branch));
    for (final moveName in ['a2a4', 'a4a5', 'a5a6', 'a6b7', 'b7a8']) {
      await move(tester, moveName);
    }
    await tap(tester, pieceName(queen));
    expect(find.textContaining('different move'), findsOneWidget);
    await move(tester, 'b7a8');
    await tap(tester, pieceName(knight));
    expect(board(tester).position.toFen(), branch.positions.last.toFen());
    expect(find.text('4 of 5 recalled on the first try'), findsOneWidget);
  });
}
