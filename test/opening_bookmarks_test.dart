import 'package:chess_solver/engine/opening_bookmark.dart';
import 'package:chess_solver/engine/pgn.dart';
import 'package:chess_solver/engine/position.dart';
import 'package:chess_solver/ui/board_view.dart';
import 'package:chess_solver/ui/progress_screen.dart';
import 'package:chess_solver/ui/progress_store.dart';
import 'package:chess_solver/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const key = 'opening_bookmarks_v1';
  const line = 'b e2e4 e7e5 g1f3';

  test('replays legal moves only and retains side and move order', () {
    for (final bad in [
      '',
      'x e2e4 e7e5',
      'w e2e4',
      'w e2e5 e7e5',
      'w e2e4 e2e3',
      'w f2f3 e7e5 g2g4 d8h4 a2a3',
      'w g1f3 g8f6 f3g1 f6g8 g1f3 g8f6 f3g1 f6g8 e2e4',
    ]) {
      expect(OpeningBookmark.decode(bad), isNull);
    }
    final a = OpeningBookmark.decode('w g1f3 g8f6 b1c3 b8c6')!;
    final b = OpeningBookmark.decode('w b1c3 b8c6 g1f3 g8f6')!;
    expect(a.positions.last.toFen(), b.positions.last.toFen());
    expect(a.id, isNot(b.id));
    expect(OpeningBookmark.keyFor(true, a.moves), isNot(a.id));
  });

  test(
    'invalid records stay isolated and duplicates collapse across reload',
    () async {
      SharedPreferences.setMockInitialValues({
        key: <String>[line, 'bad', line],
      });
      final progress = ProgressStore();
      await progress.load();
      expect(progress.unreadableBookmarks, 1);
      expect(progress.bookmarks, hasLength(1));
      expect(await progress.setBookmark('bad', saved: true), isFalse);
      await progress.setBookmark(line, saved: true);
      expect(progress.bookmarks, hasLength(1));
      await progress.setBookmark(line, saved: false);
      await progress.load();
      expect(progress.bookmarks, isEmpty);
      expect(progress.unreadableBookmarks, 1);
    },
  );

  testWidgets(
    'save a branch through Progress, reopen without its game and remove',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(390, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final progress = ProgressStore();
      const game = '[Black "You"]\n\n1. e4 e5 2. Nf3 Nc6 1-0';
      await progress.saveGame(game);
      await progress.saveGame('[Black "You"]\n\n1. e4 e5 2. Bc4 1-0');
      await progress.reviewPersonal('sample', game, clean: true);
      final history = progress.savedGames;
      final due = progress.personalCard('sample')!.due;

      Future<void> show(ProgressStore store, String label) async {
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            theme: buildTheme(Brightness.light),
            home: ProgressScreen(progress: store),
          ),
        );
        await tester.scrollUntilVisible(
          find.text(label),
          400,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      await show(progress, 'Recurring openings');
      final study = find.text('Study as Black · 1. e4 e5');
      await tester.ensureVisible(study);
      await tester.pumpAndSettle();
      await tester.tap(study);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nf3'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Bookmark branch'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove bookmark'), findsOneWidget);
      expect(progress.bookmarks.single.id, line);
      await tester.tap(find.text('Previous move'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Bookmark branch'), findsOneWidget);

      final restored = ProgressStore();
      await restored.load();
      expect(restored.savedGames, history);
      expect(restored.personalCard('sample')!.due, due);
      expect(restored.rating, progress.rating);
      expect(restored.games, isEmpty);
      for (var i = 0; i < ProgressStore.savedGameLimit; i++) {
        await restored.saveGame('[White "You"]\n[Round "$i"]\n\n1. d4 d5 1-0');
      }
      final later = ProgressStore();
      await later.load();
      expect(later.savedGames, isNot(contains(game)));
      await show(later, 'Opening bookmarks · 1');
      final saved = find.text('1. e4 e5 2. Nf3');
      await tester.ensureVisible(saved);
      await tester.pumpAndSettle();
      await tester.tap(saved);
      await tester.pumpAndSettle();
      BoardView board() => tester.widget<BoardView>(find.byType(BoardView));
      expect(board().flipped, isTrue);
      expect(board().position.toFen(), parsePgn(game).positions[3].toFen());
      await tester.tap(find.byTooltip('Start'));
      await tester.pumpAndSettle();
      expect(board().position.toFen(), Position.startFen);
      await tester.tap(find.byTooltip('End'));
      await tester.pumpAndSettle();
      expect(board().position.toFen(), parsePgn(game).positions[3].toFen());
      await tester.tap(find.byTooltip('Remove bookmark'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Opening bookmarks · 0'), findsOneWidget);
      await restored.load();
      expect(restored.bookmarks, isEmpty);
      expect(restored.savedGames, later.savedGames);
    },
  );
}
