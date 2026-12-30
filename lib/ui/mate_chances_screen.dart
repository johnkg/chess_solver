import 'package:flutter/material.dart';

import '../engine/mate_chances.dart';
import '../engine/pgn.dart';
import 'game_viewer.dart';
import 'layout.dart';

class MateChancesScreen extends StatefulWidget {
  const MateChancesScreen({
    super.key,
    required this.games,
    required this.saved,
  });

  final List<PgnGame> games;
  final int saved;

  @override
  State<MateChancesScreen> createState() => _MateChancesScreenState();
}

class _MateChancesScreenState extends State<MateChancesScreen> {
  final _examples = <({PgnGame game, MateChance chance})>[];
  int _eligible = 0;
  int _turns = 0;
  int _withChance = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _scan();
  }

  Future<void> _scan() async {
    for (final game in widget.games) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final report = mateChances(game);
      if (report == null) continue;
      _eligible++;
      _turns += report.turns;
      if (report.chances.isNotEmpty) _withChance++;
      for (final chance in report.chances) {
        _examples.add((game: game, chance: chance));
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final taken = _examples.where((e) => e.chance.taken).length;
    return Scaffold(
      appBar: AppBar(title: const Text('Mate in one')),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: screenPadding,
                children: [
                  Text('$_eligible of ${widget.saved} saved games included'),
                  const Text(
                    'We check your moves in finished games from the standard start. We skip unreadable games and those without an identified side or a move by you.',
                  ),
                  gapMedium,
                  if (_eligible == 0)
                    const Text('No eligible games yet.')
                  else ...[
                    Text('Mate available in $_withChance of $_eligible games'),
                    Text(
                      '${_examples.length} of $_turns turns had an immediate mate',
                    ),
                    if (_examples.isNotEmpty)
                      Text(
                        'You played mate on $taken of ${_examples.length} chances',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    gapSmall,
                    const Text(
                      'Each turn counts once, even with several mating moves. A different move may still win.',
                    ),
                    if (_examples.isNotEmpty)
                      const Text(
                        'Tap a turn to replay the position before your move.',
                      ),
                    for (final e in _examples)
                      ListTile(
                        title: Text('${e.game.white} vs ${e.game.black}'),
                        subtitle: Text(
                          'Move ${e.chance.ply ~/ 2 + 1} · ${e.chance.taken ? "Played mate" : "Played another move"}',
                        ),
                        trailing: const Icon(Icons.replay),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => GameViewer(
                              game: e.game,
                              initialPly: e.chance.ply,
                            ),
                          ),
                        ),
                      ),
                  ],
                ],
              ),
      ),
    );
  }
}
