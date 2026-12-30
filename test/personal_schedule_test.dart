import 'package:chess_solver/ui/progress_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('local week keeps earlier attempts across reload and distinguishes unknown dates', () async {
    SharedPreferences.setMockInitialValues({});
    var clock = DateTime(2026, 12, 31, 23, 59);
    const game = '1. e4 e5 1-0';
    final store = ProgressStore(now: () => clock);
    await store.saveGame(game);
    expect(store.personalWeek.values, everyElement(isNull));
    await store.reviewPersonal('a', game, clean: false);
    await store.reviewPersonal('a', game, clean: true);
    await store.reviewPersonal('b', game, clean: true);
    clock = DateTime(2027, 1, 1);
    await store.reviewPersonal('a', game, clean: true);
    await store.reviewPersonal('b', game, clean: false);
    final restored = ProgressStore(now: () => clock);
    await restored.load();
    expect(restored.personalWeek.values, [1, 2, null, null, null, null, null]);
    clock = DateTime(2027, 1, 7);
    await restored.reviewPersonal('a', game, clean: true);
    expect(restored.personalWeek.values, [1, 0, 0, 0, 0, 0, 1]);
    await restored.reset();
    await restored.load();
    expect(restored.personalWeek.values, everyElement(isNull));
  });

  test('personal intervals cap, early attempts, reload, reset and source expiry', () async {
    SharedPreferences.setMockInitialValues({});
    var clock = DateTime(2026, 2, 1);
    final store = ProgressStore(now: () => clock);
    const game = '1. e4 e5 1-0';
    const id = '7k/5K2/8/6Q1/8/8/8/8 w - -';
    await store.saveGame(game);
    for (final interval in [3, 7, 14, 30, 30]) {
      await store.reviewPersonal(id, game, clean: true);
      expect(store.personalReviewedToday, 1);
      final due = store.today + interval;
      expect(store.personalCard(id)?.due, due);
      await store.reviewPersonal(id, game, clean: false);
      expect(store.personalCard(id)?.due, due);
      clock = DateTime(clock.year, clock.month, clock.day + interval);
      expect(store.personalDue, 1);
      expect(store.personalReviewedToday, 0);
    }
    await store.reviewPersonal(id, game, clean: false);
    final restored = ProgressStore(now: () => clock);
    await restored.load();
    expect(restored.personalCard(id)?.due, store.today + 1);
    expect(restored.personalUpcoming, 1);
    expect(restored.personalReviewedToday, 1);
    clock = DateTime(clock.year, clock.month, clock.day + 1);
    expect(restored.personalReviewedToday, 0);
    expect(restored.puzzlesLearned, 0);
    expect(restored.srsCards, isEmpty);
    for (var i = 0; i < ProgressStore.savedGameLimit; i++) {
      await restored.saveGame('other game $i');
    }
    expect(restored.scheduledGames, isEmpty);
    expect(restored.personalReviewedToday, 0);
    await store.load();
    expect(store.personalCard(id), isNull);
  });
}
