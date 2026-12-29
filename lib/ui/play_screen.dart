import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import '../engine/clock.dart';
import '../engine/mistakes.dart' show mistakeThreshold;
import '../engine/piece.dart';
import '../engine/position.dart';
import '../engine/review.dart';
import 'board_view.dart';
import 'coach_screen.dart';
import 'game_viewer.dart';
import 'layout.dart';
import 'mistake_retry.dart';
import 'new_game_sheet.dart';
import 'pgn_dialogs.dart';
import 'play_game.dart';
import 'player_bar.dart';
import 'progress_screen.dart';
import 'progress_store.dart';
import 'rating_card.dart';
import 'review_snapshot.dart';
import 'settings_screen.dart';
import 'settings_store.dart';
import 'theme.dart';
import 'training_focus.dart';
import 'widgets.dart';

/// Play a game against the engine. After each of your moves it says whether
/// the move was fine or a mistake, and why; it also says why it replied.
class PlayScreen extends StatefulWidget {
  const PlayScreen({super.key, required this.progress, this.random, this.start});

  final ProgressStore progress;

  /// A set-up position to play from (opened from the Board tab); null for
  /// the Play tab, which starts from the normal position.
  final Position? start;

  /// Fixed source of randomness for tests.
  final Random? random;

  @override
  State<PlayScreen> createState() => _PlayScreenState();
}

class _PlayScreenState extends State<PlayScreen> {
  PlayGame? _gameState;
  bool _reverseView = false;
  bool _showReview = false;

  PlayGame get _game => _gameState!;
  Position get _pos => _game.position;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final settings = SettingsScope.of(context);
    final existing = _gameState;
    if (existing != null) {
      existing.settings = settings;
      return;
    }
    // The first game starts from the defaults in Settings.
    final created = PlayGame(
      progress: widget.progress,
      settings: settings,
      random: widget.random,
      start: widget.start,
    );
    created.addListener(_onGameChanged);
    _gameState = created;
    if (created.player != created.startPosition.turn) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && created.board.ply == 0 && !created.thinking) created.start();
      });
    }
  }

  @override
  void dispose() {
    _gameState?.removeListener(_onGameChanged);
    _gameState?.dispose();
    super.dispose();
  }

  void _onGameChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _openCoach() async {
    if (!_game.assisted && !_game.fromSetUp) {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Practice with the coach?'),
          content: const Text('Try moves, spot attacks and get advice on a copy of the board. '
              'This game will become unrated. The clock pauses while you practice.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Start practice')),
          ],
        ),
      );
      if (!mounted || accepted != true) return;
    }
    if (!_game.isMyTurn) return;
    final clock = _game.clock;
    final position = _pos;
    _game.assisted = true;
    clock?.pause(DateTime.now());
    try {
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => CoachScreen(position: position),
      ));
    } finally {
      clock?.resume(DateTime.now());
    }
  }

  Future<void> _confirmResign() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Resign this game?'),
        content: Text(_game.assisted
            ? 'This practice game will not affect your rating.'
            : 'A resignation counts as a loss in your rating.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep playing')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Resign')),
        ],
      ),
    );
    if (confirmed == true && mounted) _game.resign();
  }

  Future<void> _copyFen() async {
    final fen = _pos.toFen();
    var copied = false;
    try {
      await Clipboard.setData(ClipboardData(text: fen));
      copied = true;
    } catch (_) {
      // Browsers can deny clipboard access. Offer manual selection below.
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: copied ? const Text('Position copied as FEN') : SelectableText(fen),
      duration: Duration(seconds: copied ? 2 : 15),
    ));
  }

  void _exportPgn() => showPgnExport(context, _game.pgnText());

  Future<void> _importPgn() async {
    final game = await showPgnImport(context);
    if (game == null || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => GameViewer(game: game, progress: widget.progress)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final coach = _game.coach;
    final showCoach = coach != null;
    final arrowsFit = coach != null && coach.fen == _pos.toFen();
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.start == null ? 'Play' : 'Play from position'),
        actions: [
          IconButton(
            tooltip: 'New game',
            icon: const Icon(Icons.add),
            onPressed: _openNewGame,
          ),
          ProgressButton(progress: widget.progress),
          SettingsButton(progress: widget.progress),
          PopupMenuButton<String>(
            tooltip: 'Game options',
            icon: const Icon(Icons.more_vert),
            onSelected: (v) {
              if (v == 'flip') {
                setState(() => _reverseView = !_reverseView);
              } else if (v == 'fen') {
                unawaited(_copyFen());
              } else if (v == 'export') {
                _exportPgn();
              } else {
                _importPgn();
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(value: 'flip', child: Text('Flip board')),
              const PopupMenuItem(value: 'fen', child: Text('Copy FEN')),
              PopupMenuItem(
                value: 'export',
                enabled: _game.board.ply > 0,
                child: const Text('Export PGN'),
              ),
              const PopupMenuItem(value: 'import', child: Text('Import PGN')),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: screenPadding,
          children: [
            _opponentRow(),
            gapMedium,
            BoardFrame(
              child: Column(
                children: [
                  _bar(opponent: !_reverseView),
                  const SizedBox(height: 6),
                  BoardView(
                    position: _pos,
                    flipped: (_game.player == black) != _reverseView,
                    selected: _game.board.selected,
                    targets: _game.board.targets,
                    lastMove: _game.board.lastMoveSquares,
                    highlights: _game.isShowingFirstHint ? {_game.hintFrom} : const {},
                    arrows: arrowsFit ? coach.arrows : const [],
                    onTap: _game.onTap,
                  ),
                  const SizedBox(height: 6),
                  _bar(opponent: _reverseView),
                ],
              ),
            ),
            gapMedium,
            Text(
              _game.status,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: _pos.isCheckmate
                        ? (_pos.turn == _game.player ? context.coach.bad : context.coach.good)
                        : null,
                  ),
              textAlign: TextAlign.center,
            ),
            if (_game.ratingNote != null) ...[
              gapTiny,
              Text(
                _game.ratingNote!,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
            gapSmall,
            Wrap(
              alignment: WrapAlignment.center,
              spacing: wrapSpacing,
              runSpacing: wrapSpacing,
              children: [
                FilledButton.icon(
                  onPressed: _game.isMyTurn ? _openCoach : null,
                  icon: const Icon(Icons.school_rounded),
                  label: const Text('Coach'),
                ),
                OutlinedButton.icon(
                  onPressed: _game.isMyTurn ? _game.hint : null,
                  icon: const Icon(Icons.lightbulb_outline),
                  label: Text(_game.isShowingFirstHint ? 'Show move' : 'Hint'),
                ),
                OutlinedButton.icon(
                  onPressed: _game.canUndo ? _game.undo : null,
                  icon: const Icon(Icons.undo),
                  label: const Text('Take back'),
                ),
                OutlinedButton.icon(
                  onPressed: _game.entries.isEmpty
                      ? null
                      : () => setState(() => _showReview = !_showReview),
                  icon: const Icon(Icons.fact_check_outlined),
                  label: const Text('Game review'),
                ),
                OutlinedButton.icon(
                  onPressed: !_game.isOver && _game.board.ply > 0 ? _confirmResign : null,
                  icon: const Icon(Icons.flag_outlined),
                  label: const Text('Resign'),
                ),
                OutlinedButton.icon(
                  onPressed: _game.newGame,
                  icon: const Icon(Icons.restart_alt),
                  label: const Text('New game'),
                ),
              ],
            ),
            if (_game.engineNote != null || showCoach) ...[
              gapMedium,
              CoachCard(
                text: [
                  if (showCoach) coach.text,
                  ?_game.engineNote,
                ].join('\n\n'),
              ),
            ],
            if ((_showReview || _game.isOver) && _game.entries.isNotEmpty) ...[
              gapMedium,
              _reviewCard(context),
            ],
            gapLarge,
            RatingCard(progress: widget.progress),
          ],
        ),
      ),
    );
  }

  Future<void> _openNewGame() async {
    final choice = await showNewGameSheet(
      context,
      level: _game.level,
      side: _game.sideChoice,
      control: _game.control,
      rating: widget.progress.rating,
      matchRating: _game.settings.matchRating,
    );
    if (choice == null || !mounted) return;
    _game.startWith(
      level: choice.level,
      side: choice.side,
      control: choice.control,
      matchRating: choice.matchRating,
    );
  }

  /// Who you play and how; tap to change it (this starts a new game).
  Widget _opponentRow() {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context).textTheme;
    final side = _game.player == white ? 'White' : 'Black';
    final clock = _game.control == TimeControl.off ? '' : ' · ${_game.control.label}';
    return Material(
      color: scheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: _openNewGame,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_game.level.label, style: theme.titleMedium),
                      Text(
                        'About ${_game.level.elo} · you are $side$clock',
                        style: theme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                const Chip(label: Text('Change')),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The strip beside each side of the board, including when reversed.
  Widget _bar({required bool opponent}) {
    final side = opponent ? 1 - _game.player : _game.player;
    final other = 1 - side;
    final mine = _game.board.capturedBy(side);
    final theirs = _game.board.capturedBy(other);
    int value(List<int> l) => l.fold(0, (sum, t) => sum + pieceValue(t));
    final clock = _game.clock;
    return PlayerBar(
      name: opponent ? _game.level.title : 'You',
      captured: mine,
      capturedColor: other,
      lead: value(mine) - value(theirs),
      clockMs: clock?.remaining(side, DateTime.now()),
      active: _pos.turn == side && !_game.isOver,
    );
  }

  Widget _reviewCard(BuildContext context) {
    final theme = Theme.of(context);
    final entries = _game.entries;
    final mistakes = entries.where((e) => e.isMistake).toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Game review', style: theme.textTheme.titleMedium),
            gapTiny,
            if (!_game.isOver)
              Text(reviewSummary(entries))
            else ...[
              TrainingFocus(progress: widget.progress),
              Text('${entries.length} reviewed · ${mistakes.length} to retry'),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('Your move ratings'),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Offline estimates from a 3-ply search. Deeper analysis may differ. '
                    'Best includes ties. Loss is measured against the top move for your side '
                    'in centipawns (100 cp = 1 pawn). Below $mistakeThreshold cp is within '
                    'margin. Mate lines are rated separately.',
                    style: theme.textTheme.bodySmall,
                  ),
                  for (final e in entries)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text('${e.number} ${e.san}  ·  ${moveClassification(e.scores)}'),
                    ),
                ],
              ),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('Performance by phase'),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Builder(
                    builder: (_) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final row in phaseReports(entries).entries) ...[
                          Text(row.key.label, style: theme.textTheme.titleSmall),
                          Text(row.value.summary),
                          gapSmall,
                        ],
                      ],
                    ),
                  ),
                  Text(
                    'Estimated before each move. Endgame takes priority when both sides '
                    'together have at most four knights, bishops, rooks and queens in total. '
                    'Otherwise moves 1–10 are opening and later moves are middlegame.\n\n'
                    'Your 3-ply engine ratings include ties. Unrated moves and unavoidable '
                    'mates are excluded. Percentages need five rated moves per phase. '
                    'These are estimates.',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ],
            for (final e in mistakes) ...[
              gapLarge,
              if (_game.isOver && e.mistake!.loss > 0)
                OutlinedButton.icon(
                  icon: const Icon(Icons.replay),
                  label: Text('Retry ${e.number} ${e.san}'),
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => MistakeRetry(entry: e),
                  )),
                ),
              ReviewSnapshot(entry: e, flipped: _game.player == black),
            ],
            if (mistakes.any((e) => e.missedKey != null)) ...[
              gapMedium,
              const Text('Saved to your weak spots: see the Practice tab.'),
            ],
          ],
        ),
      ),
    );
  }
}
