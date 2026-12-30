import 'dart:convert';

import 'package:chess_solver/ui/progress_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('weekly goal edits leave history, schedule and rating intact', () async {
    SharedPreferences.setMockInitialValues({});
    final store = ProgressStore(now: () => DateTime(2027, 1, 2));
    const game = '1. e4 e5 1-0';
    await store.saveGame(game);
    await store.reviewPersonal('a', game, clean: true);
    final week = store.personalWeek;
    final due = store.personalCard('a')!.due;
    final rating = store.rating;
    expect(store.goalDays, 0);
    await store.setGoalDays(1);
    await store.setGoalDays(7);
    await store.load();
    expect(store.goalDays, 7);
    expect(store.personalWeek, week);
    expect(store.personalCard('a')!.due, due);
    expect(store.rating, rating);
    await store.reset();
    await store.load();
    expect(store.goalDays, 0);
  });

  test('recorded days survive the weekly window and a local midnight', () async {
    SharedPreferences.setMockInitialValues({});
    // Model a local offset change across a short calendar day.
    var instant = DateTime.utc(2026, 3, 8, 4, 59);
    var offset = const Duration(hours: -5);
    DateTime localClock() => instant.add(offset);
    final store = ProgressStore(now: localClock);
    const game = '1. e4 e5 1-0';
    await store.saveGame(game);
    expect(store.personalReviewStreak, isNull);
    await store.reviewPersonal('a', game, clean: false);
    await store.reviewPersonal('a', game, clean: true);
    await store.reviewPersonal('b', game, clean: true);
    expect(store.personalReviewStreak, 1);
    instant = instant.add(const Duration(minutes: 1));
    await store.reviewPersonal('b', game, clean: true); // Early.
    expect(store.personalReviewStreak, 1);
    expect(store.personalReviewedToday, 0);
    await store.reviewPersonal('a', game, clean: false);
    offset = const Duration(hours: -4);
    instant = instant.add(const Duration(hours: 23));
    for (var i = 3; i <= 10; i++) {
      await store.reviewPersonal('a', game, clean: false);
      expect(store.personalReviewStreak, i);
      instant = instant.add(const Duration(days: 1));
    }
    final restored = ProgressStore(now: localClock);
    await restored.load();
    expect(restored.personalReviewStreak, 10);
    expect(restored.weeklyPositions, (distinct: 1, revisited: 1));
    instant = instant.add(const Duration(days: 1));
    expect(restored.personalReviewStreak, 0);
    await restored.reviewPersonal('a', game, clean: true);
    expect(restored.personalReviewStreak, 1);
    await restored.reset();
    await restored.load();
    expect(restored.personalReviewStreak, isNull);
  });

  test('upgrade uses logged dates and ignores the empty weekly boundary', () async {
    final store = ProgressStore(now: () => DateTime(2026, 1, 1));
    final day = store.today;
    SharedPreferences.setMockInitialValues({
      'personal_activity_v1': jsonEncode({
        '${day - 2}': [],
        '${day - 1}': ['a'],
        '$day': ['a', 'b'],
      }),
    });
    await store.load();
    expect(store.personalReviewStreak, 2);
  });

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
    expect(restored.weeklyPositions, (distinct: 2, revisited: 1));
    clock = DateTime(2027, 1, 7);
    await restored.reviewPersonal('a', game, clean: true);
    expect(restored.personalWeek.values, [1, 0, 0, 0, 0, 0, 1]);
    expect(restored.weeklyPositions, (distinct: 1, revisited: 1));
    clock = DateTime(2027, 1, 8);
    expect(restored.weeklyPositions, (distinct: 1, revisited: 0));
    await restored.reset();
    await restored.load();
    expect(restored.personalWeek.values, everyElement(isNull));
    expect(restored.weeklyPositions, (distinct: 0, revisited: 0));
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
