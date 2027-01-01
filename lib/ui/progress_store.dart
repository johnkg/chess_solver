import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../engine/daily.dart';
import '../engine/mistakes.dart';
import '../engine/opening_bookmark.dart';
import '../engine/rating.dart';
import '../engine/review.dart';
import '../engine/srs.dart';

/// Remembers which puzzles are solved. Storage failures are ignored: the
/// app still works, it just forgets between runs.
class ProgressStore extends ChangeNotifier {
  ProgressStore({this.now});

  final DateTime Function()? now;
  int get today => dayNumber(now?.call() ?? DateTime.now());

  static const _personalKey = 'personal_reviews_v1';
  final Map<String, ({String game, SrsCard card})> _personal = {};

  SrsCard? personalCard(String id) => _personal[id]?.card;
  List<String> get scheduledGames => _personal.values.map((v) => v.game).toSet().toList();
  bool scheduledIn(String id, String game) => _personal[id]?.game == game;
  int get personalDue => _personal.values.where((v) => v.card.due <= today).length;
  int get personalUpcoming => _personal.length - personalDue;

  // Keep dates for the ongoing run without extending puzzle ID retention.
  static const _streakKey = 'personal_review_days_v1';
  final Set<int> _reviewDays = {};

  /// Null means tracking hasn't started. Today can still be completed.
  int? get personalReviewStreak {
    final day = today;
    if (!_activity.keys.any((d) => d <= day)) return null;
    final end = _reviewDays.contains(day) ? day : day - 1;
    var length = 0;
    while (_reviewDays.contains(end - length)) {
      length++;
    }
    return length;
  }

  static const _goalKey = 'personal_weekly_goal_days_v1';
  int _goalDays = 0;

  /// Zero means the optional rolling goal is off.
  int get goalDays => _goalDays;

  Future<void> setGoalDays(int days) async {
    RangeError.checkValueInInterval(days, 0, 7);
    _goalDays = days;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_goalKey, _goalDays);
    } catch (_) {
      // Session-only when storage is unavailable.
    }
  }

  static const _activityKey = 'personal_activity_v1';
  final Map<int, Set<String>> _activity = {};

  /// Old schedules lose previous attempts when a card advances. Never
  /// extrapolate past activity from the current schedule.
  Map<int, int?> get personalWeek {
    final day = today;
    final first = _activity.keys.fold(day + 1, (a, b) => a < b ? a : b);
    return {
      for (var d = day; d > day - 7; d--)
        d: d < first ? null : (_activity[d]?.length ?? 0),
    };
  }

  /// Each day's set contains accepted new or due reviews only. Multiple
  /// returns to a position still count as a single revisited position.
  ({int distinct, int revisited}) get weeklyPositions {
    final seen = <String>{};
    final repeated = <String>{};
    for (final day in personalWeek.keys) {
      for (final id in _activity[day] ?? const <String>{}) {
        if (!seen.add(id)) repeated.add(id);
      }
    }
    return (distinct: seen.length, revisited: repeated.length);
  }

  void _loadActivity(String? encoded) {
    _activity.clear();
    if (encoded == null) return;
    try {
      final data = jsonDecode(encoded);
      if (data is! Map) return;
      for (final row in data.entries) {
        final day = int.tryParse(row.key.toString());
        final ids = row.value;
        if (day == null || ids is! List || ids.any((id) => id is! String)) {
          _activity.clear();
          return;
        }
        _activity[day] = ids.cast<String>().toSet();
      }
    } on FormatException {
      _activity.clear();
    }
  }

  /// Before tracking starts, today's retained cards still provide evidence.
  /// reviewPersonal sets due to the local review day plus the box interval.
  int get personalReviewedToday {
    final day = today;
    if (_activity.isNotEmpty) return _activity[day]?.length ?? 0;
    return _personal.values.where((item) {
      final card = item.card;
      return card.due - srsIntervals[card.box] == day;
    }).length;
  }

  // The original game mistake counts as the initial miss. A clean
  // first practice therefore starts at three days, capped at thirty.
  Future<void> reviewPersonal(String id, String game, {required bool clean}) async {
    final day = today;
    final previous = personalCard(id);
    if (!_saved.contains(game) || (previous != null && previous.due > day)) return;
    final box = clean ? ((previous?.box ?? 0) + 1).clamp(0, srsIntervals.length - 1).toInt() : 0;
    final card = SrsCard(box: box, due: day + srsIntervals[box]);
    // Seed only today's verifiable schedule updates on upgrade.
    if (_activity.isEmpty) {
      _activity[day] = {
        for (final e in _personal.entries)
          if (e.value.card.due - srsIntervals[e.value.card.box] == day) e.key,
      };
    }
    // Preserve the tracking boundary when the first logged day ages out.
    final oldest = day - 6;
    if (_activity.keys.any((d) => d < oldest)) {
      _activity.removeWhere((d, _) => d < oldest);
      _activity.putIfAbsent(oldest, () => <String>{});
    }
    _activity.putIfAbsent(day, () => <String>{}).add(id);
    _reviewDays.add(day);
    var start = day;
    while (_reviewDays.contains(start - 1)) {
      start--;
    }
    _reviewDays.removeWhere((d) => d < start);
    _personal[id] = (game: game, card: card);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await _savePersonal(prefs);
      await prefs.setString(_activityKey, jsonEncode({
        for (final e in _activity.entries) e.key.toString(): e.value.toList(),
      }));
      await prefs.setStringList(_streakKey, [for (final d in _reviewDays) d.toString()]);
    } catch (_) {
      // Session-only when storage is unavailable.
    }
  }

  Future<void> _savePersonal(SharedPreferences prefs) async {
    await prefs.setString(_personalKey, jsonEncode({
      for (final game in scheduledGames)
        game: [
          for (final e in _personal.entries)
            if (e.value.game == game) e.value.card.encode(e.key),
        ],
    }));
  }

  void _loadPersonal(String? encoded) {
    _personal.clear();
    if (encoded == null) return;
    try {
      final data = jsonDecode(encoded);
      if (data is! Map) return;
      for (final game in _saved) {
        final rows = data[game];
        if (rows is! List) continue;
        for (final row in rows.whereType<String>()) {
          if (SrsCard.decode(row) case (final id, final card)) {
            _personal[id] = (game: game, card: card);
          }
        }
      }
    } on FormatException {
      // A malformed review schedule must not affect PGN history.
    }
  }

  /// Puzzle ids were renumbered when the library grew, so earlier saved marks
  /// (key 'solved_puzzles') are not read any more.
  static const String _key = 'solved_puzzles_v10';

  static const String _missKey = 'missed_ideas';
  static const String _gamesKey = 'rated_games';
  static const String _dailyKey = 'daily_days';
  static const String _srsKey = 'srs_cards';
  static const String _rushKey = 'rush_best';
  static const String _trainingKey = 'saved_training_v1';
  static const _openingKey = 'opening_reviews_v1';
  final Map<String, SrsCard> _openingReviews = {};

  /// Only the latest scheduled result survives. Box zero means a miss or reveal.
  bool? lastOpeningClean(String id) {
    final card = _openingReviews[id];
    return card == null ? null : card.box > 0;
  }

  int? openingDue(String id) => _openingReviews[id]?.due;

  Future<bool> _saveOpeningReviews(SharedPreferences prefs) =>
      prefs.setStringList(_openingKey, [
        for (final e in _openingReviews.entries) e.value.encode(e.key),
      ]);

  Future<bool> reviewOpening(String id, {required bool clean}) async {
    final day = today;
    final previous = _openingReviews[id];
    if (!hasBookmark(id) || (previous != null && previous.due > day)) {
      return true;
    }
    final box = clean
        ? ((previous?.box ?? 0) + 1).clamp(0, srsIntervals.length - 1).toInt()
        : 0;
    _openingReviews[id] = SrsCard(box: box, due: day + srsIntervals[box]);
    notifyListeners();
    try {
      return await _saveOpeningReviews(await SharedPreferences.getInstance());
    } catch (_) {
      return false;
    }
  }

  static const _bookmarkKey = 'opening_bookmarks_v1';
  final Map<String, OpeningBookmark> _bookmarks = {};
  final List<String> _unreadable = [];

  List<OpeningBookmark> get bookmarks => List.unmodifiable(_bookmarks.values);
  bool hasBookmark(String id) => _bookmarks.containsKey(id);
  int get unreadableBookmarks => _unreadable.length;

  void _loadBookmarks(Object? rows) {
    _bookmarks.clear();
    _unreadable.clear();
    if (rows is! List) return;
    for (final id in rows.whereType<String>()) {
      final branch = OpeningBookmark.decode(id);
      if (branch == null) {
        _unreadable.add(id);
      } else {
        _bookmarks[id] = branch;
      }
    }
  }

  Future<bool> setBookmark(String id, {required bool saved}) async {
    if (saved == hasBookmark(id)) return true;
    final prune = !saved && _openingReviews.remove(id) != null;
    if (saved) {
      final branch = OpeningBookmark.decode(id);
      if (branch == null) return false;
      _bookmarks[id] = branch;
    } else {
      _bookmarks.remove(id);
    }
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      final ok = await prefs.setStringList(_bookmarkKey, [..._bookmarks.keys, ..._unreadable]);
      return ok && (!prune || await _saveOpeningReviews(prefs));
    } catch (_) {
      return false;
    }
  }

  static const String _savedKey = 'saved_games';
  static const String _puzzleRatingKey = 'puzzle_rating';
  static const String _puzzleCountKey = 'puzzle_rated_count';

  /// How many finished games are kept for later review.
  static const int savedGameLimit = 20;

  final Set<String> _solved = {};
  final Map<String, int> _missed = {};
  final List<GameRecord> _games = [];
  final Set<int> _daily = {};
  final Map<String, SrsCard> _srs = {};
  final List<String> _saved = [];

  // Exact PGN keys follow the same deduplication and eviction as saved games.
  final Map<String, Set<MistakeKind>> _training = {};

  int get reviewedGames => _training.length;
  int gamesWith(MistakeKind kind) => _training.values.where((kinds) => kinds.contains(kind)).length;

  List<String> puzzleSources(MistakeKind kind) {
    if (reviewedGames < 3 || gamesWith(kind) < 2) return const [];
    return _saved.where((pgn) => _training[pgn]?.contains(kind) == true).take(3).toList();
  }

  void _loadTraining(String? encoded) {
    _training.clear();
    if (encoded == null) return;
    try {
      final data = jsonDecode(encoded);
      if (data is! Map) return;
      for (final pgn in _saved) {
        final names = data[pgn];
        if (names is! List) continue;
        final kinds = MistakeKind.values.where((kind) => names.contains(kind.name)).toSet();
        if (kinds.length == names.length) _training[pgn] = kinds;
      }
    } on FormatException {
      // The PGN history remains usable without its training summaries.
    }
  }
  int _rushBest = 0;
  int _puzzleRating = startRating;
  int _puzzlesRated = 0;

  /// Puzzle rating: starts at [startRating]; moves with each puzzle tried for
  /// the first time against that puzzle's [tierRating].
  int get puzzleRating => _puzzleRating;

  /// Puzzles that have counted for [puzzleRating].
  int get puzzlesRated => _puzzlesRated;

  /// Puzzles being re-reviewed (missed before), by id.
  Map<String, SrsCard> get srsCards => Map.unmodifiable(_srs);

  /// Puzzles that graduated from review are not tracked here; this counts them.
  int get puzzlesLearned => _learned;
  int _learned = 0;

  /// Puzzle ids due for review on [today].
  List<String> dueForReview(int today) => dueIds(_srs, today);

  /// A puzzle was attempted: [correct] means solved with no miss and no hint.
  Future<void> recordReview(String id, {required bool correct, required int today}) async {
    final before = _srs[id];
    final after = afterReview(before, correct: correct, today: today);
    if (after == null) {
      if (_srs.remove(id) == null) return;
      _learned++;
    } else {
      _srs[id] = after;
    }
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_srsKey, [for (final e in _srs.entries) e.value.encode(e.key)]);
      await prefs.setInt('$_srsKey.learned', _learned);
    } catch (_) {
      // No storage available.
    }
  }

  /// Best Puzzle Rush score.
  int get rushBest => _rushBest;

  /// Keeps [score] if it beats the best; returns whether it did.
  Future<bool> recordRush(int score) async {
    if (score <= _rushBest) return false;
    _rushBest = score;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_rushKey, score);
    } catch (_) {
      // No storage available.
    }
    return true;
  }

  /// PGN texts of the last finished games, newest first.
  List<String> get savedGames => List.unmodifiable(_saved);

  /// Keeps a finished game's PGN for review later.
  Future<void> saveGame(String pgn, {List<ReviewEntry> entries = const []}) async {
    _saved
      ..remove(pgn)
      ..insert(0, pgn);
    if (_saved.length > savedGameLimit) _saved.removeRange(savedGameLimit, _saved.length);
    _personal.removeWhere((_, value) => !_saved.contains(value.game));
    _training.removeWhere((key, _) => !_saved.contains(key));
    if (entries.isNotEmpty && entries.every((entry) => entry.scores != null)) {
      _training[pgn] = {
        for (final entry in entries)
          if (entry.mistake != null) entry.mistake!.kind,
      };
    }
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_savedKey, _saved);
      await _savePersonal(prefs);
      await prefs.setString(_trainingKey, jsonEncode({
        for (final e in _training.entries) e.key: [for (final kind in e.value) kind.name],
      }));
    } catch (_) {
      // No storage available.
    }
  }

  /// Day numbers (see `dayNumber`) on which the daily puzzle was solved.
  Set<int> get dailyDays => Set.unmodifiable(_daily);

  /// The daily puzzle of [day] was solved.
  Future<void> markDaily(int day) async {
    if (!_daily.add(day)) return;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_dailyKey, [for (final d in _daily) '$d']);
    } catch (_) {
      // No storage available.
    }
  }

  /// Rated games against the engine, oldest first.
  List<GameRecord> get games => List.unmodifiable(_games);

  /// Current rating: starts at [startRating], moves with each rated game.
  int get rating => _games.isEmpty ? startRating : _games.last.ratingAfter;

  /// Highest rating reached.
  int get peakRating =>
      _games.fold(startRating, (best, g) => g.ratingAfter > best ? g.ratingAfter : best);

  /// How often each idea (see `weakKey`) was missed, net of later successes.
  Map<String, int> get missed => Map.unmodifiable(_missed);

  Set<String> get solved => Set.unmodifiable(_solved);

  bool isSolved(String id) => _solved.contains(id);

  static const _viewedKey = 'viewed_lessons';
  final Set<String> _viewed = {};

  bool viewed(String id) => _viewed.contains(id);

  Future<void> markViewed(String id) async {
    if (!_viewed.add(id)) return;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_viewedKey, _viewed.toList());
    } catch (_) {
      // Keep the session progress if storage is unavailable.
    }
  }

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _viewed.addAll(prefs.getStringList(_viewedKey) ?? const <String>[]);
      _solved
        ..clear()
        ..addAll(prefs.getStringList(_key) ?? const <String>[]);
      _missed.clear();
      for (final line in prefs.getStringList(_missKey) ?? const <String>[]) {
        final i = line.lastIndexOf(':');
        final n = i < 0 ? null : int.tryParse(line.substring(i + 1));
        if (n != null && n > 0) _missed[line.substring(0, i)] = n;
      }
      _games
        ..clear()
        ..addAll([
          for (final line in prefs.getStringList(_gamesKey) ?? const <String>[])
            ?GameRecord.decode(line),
        ]);
      _daily
        ..clear()
        ..addAll([
          for (final d in prefs.getStringList(_dailyKey) ?? const <String>[])
            ?int.tryParse(d),
        ]);
      _srs
        ..clear()
        ..addEntries([
          for (final line in prefs.getStringList(_srsKey) ?? const <String>[])
            if (SrsCard.decode(line) case (final id, final card)) MapEntry(id, card),
        ]);
      _learned = prefs.getInt('$_srsKey.learned') ?? 0;
      _rushBest = prefs.getInt(_rushKey) ?? 0;
      _puzzleRating = prefs.getInt(_puzzleRatingKey) ?? startRating;
      _puzzlesRated = prefs.getInt(_puzzleCountKey) ?? 0;
      _saved
        ..clear()
        ..addAll(prefs.getStringList(_savedKey) ?? const <String>[]);
      _loadBookmarks(prefs.get(_bookmarkKey));
      _openingReviews.clear();
      final reviews = prefs.get(_openingKey);
      if (reviews is List) {
        for (final row in reviews.whereType<String>()) {
          if (SrsCard.decode(row) case (final id, final card)) {
            if (hasBookmark(id) && card.due >= 0) _openingReviews[id] = card;
          }
        }
      }
      _loadTraining(prefs.getString(_trainingKey));
      _loadPersonal(prefs.getString(_personalKey));
      _loadActivity(prefs.getString(_activityKey));
      final goal = prefs.get(_goalKey);
      _goalDays = goal is int && goal >= 1 && goal <= 7 ? goal : 0;
      // Seed upgrades from actual logged days only. The empty boundary
      // marker and the latest due dates are not evidence of reviews.
      _reviewDays
        ..clear()
        ..addAll([
          for (final e in _activity.entries)
            if (e.value.isNotEmpty) e.key,
        ]);
      if (_reviewDays.isNotEmpty) {
        final saved = prefs.getStringList(_streakKey) ?? const <String>[];
        final older = saved.map(int.tryParse).whereType<int>().toSet();
        var first = _reviewDays.reduce((a, b) => a < b ? a : b);
        while (older.contains(first - 1)) {
          _reviewDays.add(--first);
        }
      }
      notifyListeners();
    } catch (_) {
      // No storage available.
    }
  }

  /// Records a finished game against an opponent of [opponentElo] and returns
  /// the new rating. [score] is 1, 0.5 or 0.
  Future<int> recordGame(int opponentElo, double score) async {
    final after = updatedRating(rating, opponentElo, score, games: _games.length);
    _games.add(GameRecord(opponentElo: opponentElo, score: score, ratingAfter: after));
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_gamesKey, [for (final g in _games) g.encode()]);
    } catch (_) {
      // No storage available.
    }
    return after;
  }

  /// A puzzle of difficulty [tier] was tried: [solved] means solved cleanly
  /// (no miss, no hint). Returns the new puzzle rating.
  Future<int> recordPuzzle(int tier, {required bool solved}) async {
    _puzzleRating = updatedRating(_puzzleRating, tierRating(tier), solved ? 1 : 0, games: _puzzlesRated);
    _puzzlesRated++;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_puzzleRatingKey, _puzzleRating);
      await prefs.setInt(_puzzleCountKey, _puzzlesRated);
    } catch (_) {
      // No storage available.
    }
    return _puzzleRating;
  }

  Future<void> markSolved(String id) async {
    if (!_solved.add(id)) return;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_key, _solved.toList());
    } catch (_) {
      // No storage available.
    }
  }

  /// The player missed [key]; it moves up the weak-spot list.
  Future<void> recordMiss(String key) async {
    _missed[key] = (_missed[key] ?? 0) + 1;
    notifyListeners();
    await _saveMissed();
  }

  /// The player found [key] when it mattered; it moves down the list.
  Future<void> relieve(String key) async {
    final n = _missed[key] ?? 0;
    if (n <= 0) return;
    if (n == 1) {
      _missed.remove(key);
    } else {
      _missed[key] = n - 1;
    }
    notifyListeners();
    await _saveMissed();
  }

  Future<void> _saveMissed() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _missKey,
        [for (final e in _missed.entries) '${e.key}:${e.value}'],
      );
    } catch (_) {
      // No storage available.
    }
  }

  Future<void> reset() async {
    _solved.clear();
    _missed.clear();
    _games.clear();
    _daily.clear();
    _srs.clear();
    _openingReviews.clear();
    _goalDays = 0;
    _reviewDays.clear();
    _activity.clear();
    _personal.clear();
    _bookmarks.clear();
    _unreadable.clear();
    _saved.clear();
    _training.clear();
    _learned = 0;
    _rushBest = 0;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key);
      await prefs.remove(_missKey);
      await prefs.remove(_gamesKey);
      await prefs.remove(_dailyKey);
      await prefs.remove(_srsKey);
      await prefs.remove('$_srsKey.learned');
      await prefs.remove(_rushKey);
      await prefs.remove(_savedKey);
      await prefs.remove(_bookmarkKey);
      await prefs.remove(_openingKey);
      await prefs.remove(_trainingKey);
      await prefs.remove(_activityKey);
      await prefs.remove(_goalKey);
      await prefs.remove(_streakKey);
      await prefs.remove(_personalKey);
    } catch (_) {
      // No storage available.
    }
  }
}
