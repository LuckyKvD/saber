import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/games/cards.dart';
import 'package:saber/data/games/game_sound.dart';
import 'package:saber/data/games/game_voice.dart';
import 'package:saber/data/games/offiziersskat.dart';
import 'package:saber/data/games/saved_games.dart';
import 'package:saber/data/games/skat.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/card_widgets.dart';
import 'package:saber/pages/games/duel_common.dart';
import 'package:saber/pages/games/game_rules.dart';

const _gameKey = 'offskat';
const _computer = 'Computer';

/// Offiziersskat gegen den Computer oder zu zweit an einem Gerät. Jede Änderung wird gemerkt.
class OffiziersskatPage extends StatefulWidget {
  const OffiziersskatPage({super.key, this.seed, this.resumeLast = true, this.aiDelay = const Duration(milliseconds: 900)});

  /// Feste Mischung (Tests).
  final int? seed;
  final bool resumeLast;
  final Duration aiDelay;

  @override
  State<OffiziersskatPage> createState() => _OffiziersskatPageState();
}

class _OffiziersskatPageState extends State<OffiziersskatPage> {
  late Offiziersskat _g;
  late SavedGame _sg;
  late final _rnd = widget.seed == null ? Random() : Random(widget.seed);
  var _score = [0, 0];
  var _ended = false;
  var _running = false;

  /// Zählt jede neue Auslage, damit ein wartender Computerzug der alten nichts mehr tut.
  var _round = 0;

  bool get _vsAi => _sg.mode == 'ai';
  List<String> get _names => [_sg.p1, _sg.p2];
  bool _isAi(int p) => _vsAi && p == 1;

  @override
  void initState() {
    super.initState();
    final last = widget.resumeLast ? SavedGames.last(_gameKey) : null;
    if (last == null || !_load(last)) _newMatch(mode: 'ai', level: stows.duelLevel.value, p1: 'Du', p2: _computer, name: duelDefaultName('Offiziersskat'), first: true);
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_run()));
  }

  @override
  void dispose() {
    _round++;
    unawaited(GameVoice.stop());
    super.dispose();
  }

  bool _load(SavedGame s) {
    final x = s.extra;
    final g = Offiziersskat.fromJson(x?['g']);
    if (g == null) return false;
    _g = g;
    _sg = s;
    final sc = x?['score'];
    _score = sc is List && sc.length == 2 ? [sc[0] as int, sc[1] as int] : [0, 0];
    _ended = x?['done'] == true;
    _round++;
    return true;
  }

  void _newMatch({required String mode, required int level, required String p1, required String p2, required String name, bool first = false}) {
    _sg = SavedGame(id: SavedGames.newId(), game: _gameKey, name: name, mode: mode, level: level, p1: p1, p2: p2);
    _score = [0, 0];
    _deal(0, save: !first);
  }

  void _deal(int forehand, {bool save = true}) {
    _g = Offiziersskat.deal(_rnd, forehand: forehand);
    _ended = false;
    _sg.result = null;
    _round++;
    if (save) _save();
  }

  void _save() {
    _sg.extra = {'g': _g.toJson(), 'score': _score, if (_ended) 'done': true};
    SavedGames.upsert(_sg);
  }

  void _say(String text, {int seat = -1}) {
    if (stows.skatVoice.value) unawaited(GameVoice.speak(text, seat: seat));
  }

  Future<void> _announce(SkatKind k) async {
    final p = _g.forehand;
    setState(() => _g.announce(k));
    _save();
    _say(_names[p] == 'Du' ? 'Du sagst ${k.label} an' : '${_names[p]} sagt ${k.label} an', seat: p);
    await _run();
  }

  Future<void> _tap(int p, PlayingCard c) async {
    if (_running || _isAi(p) || !_g.legal(p).contains(c)) return;
    setState(() => _g.play(c));
    GameSound.play('card');
    _save();
    await _run();
  }

  /// Computerzüge und volle Stiche abarbeiten.
  Future<void> _run() async {
    if (_running) return;
    _running = true;
    final round = _round;
    bool stale() => !mounted || round != _round;
    try {
      while (!stale() && !_g.over) {
        if (_g.announcing) {
          if (!_isAi(_g.forehand)) break;
          await Future<void>.delayed(widget.aiDelay);
          if (stale()) break;
          final k = OffAi.announce(_g);
          setState(() => _g.announce(k));
          _save();
          _say('Ich sage ${k.label} an', seat: 1);
        } else if (_g.trickFull) {
          await Future<void>.delayed(widget.aiDelay * 1.5);
          if (stale()) break;
          setState(_g.collect);
          _save();
        } else if (_isAi(_g.turn)) {
          await Future<void>.delayed(widget.aiDelay);
          if (stale()) break;
          final c = OffAi.choose(_g, _sg.level, _rnd);
          setState(() => _g.play(c));
          GameSound.play('card');
          _save();
        } else {
          break;
        }
      }
    } finally {
      _running = false;
    }
    if (mounted && round != _round) return _run();
    if (mounted && _g.over && !_ended) await _finish();
  }

  Future<void> _finish() async {
    _ended = true;
    final d = _g.forehand;
    _score[d] += _g.score;
    final winner = _g.winner;
    _sg.result = '${_names[winner]} gewinnt';
    _save();
    setState(() {});
    final reason = '${_g.resultText}\nStand: ${_sg.p1} ${_score[0]} · ${_sg.p2} ${_score[1]}';
    if (stows.skatVoice.value && stows.skatQuips.value) {
      final q = GameVoice.skatQuip(_g.won ? 'won' : 'lost', _rnd, chance: 1);
      if (q != null) _say('${_names[d] == 'Du' ? 'Du' : _names[d]} ${_g.won ? 'gewinnt' : 'verliert'}. $q');
    } else {
      _say(_sg.result!);
    }
    const againKey = Key('offskat-again');
    final bool? again;
    if (_vsAi) {
      again = await showDuelEnd(context, game: 'Offiziersskat', keyPrefix: 'offs', level: _sg.level, outcome: winner == 0 ? DuelOutcome.win : DuelOutcome.loss, reason: reason, againKey: againKey);
    } else {
      again = await showHumanEnd(context, title: '${_names[winner]} gewinnt', reason: reason, againKey: againKey, celebrate: true);
    }
    if (again == true && mounted) await _next();
  }

  /// Nächstes Spiel derselben Partie: die Vorhand wechselt, der Punktestand bleibt.
  Future<void> _next() async {
    setState(() => _deal(1 - _g.forehand));
    await _run();
  }

  Future<void> _newDialog() async {
    var mode = _sg.mode;
    var level = _sg.level.clamp(1, 3);
    final p1 = TextEditingController(text: _vsAi ? 'Spieler 1' : _sg.p1);
    final p2 = TextEditingController(text: _vsAi ? 'Spieler 2' : _sg.p2);
    final ok = await showDialog<bool>(
      useRootNavigator: false,
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setS) => AlertDialog(
          title: const Text('Neue Partie: Offiziersskat'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                RadioGroup<String>(
                  groupValue: mode,
                  onChanged: (v) => setS(() => mode = v ?? mode),
                  child: const Column(
                    children: [
                      RadioListTile<String>(key: Key('offskat-ai'), value: 'ai', title: Text('Gegen den Computer'), dense: true),
                      RadioListTile<String>(key: Key('offskat-table'), value: 'table', title: Text('Zwei Spieler an einem Gerät'), subtitle: Text('Die obere Auslage steht auf dem Kopf'), dense: true),
                    ],
                  ),
                ),
                if (mode == 'ai')
                  Wrap(
                    spacing: 8,
                    children: [for (var l = 1; l <= 3; l++) ChoiceChip(key: Key('offskat-level-$l'), label: Text(duelLevelName(l)), selected: level == l, onSelected: (_) => setS(() => level = l))],
                  )
                else ...[
                  TextField(contextMenuBuilder: federContextMenu, controller: p1, maxLength: 16, decoration: const InputDecoration(labelText: 'Name (unten)')),
                  TextField(contextMenuBuilder: federContextMenu, controller: p2, maxLength: 16, decoration: const InputDecoration(labelText: 'Name (oben)')),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Abbrechen')),
            FilledButton(key: const Key('offskat-start'), onPressed: () => Navigator.pop(c, true), child: const Text('Starten')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final ai = mode == 'ai';
    stows.duelLevel.value = level;
    String named(TextEditingController t, String fallback) => t.text.trim().isEmpty ? fallback : t.text.trim();
    setState(() => _newMatch(mode: mode, level: level, p1: ai ? 'Du' : named(p1, 'Spieler 1'), p2: ai ? _computer : named(p2, 'Spieler 2'), name: duelDefaultName('Offiziersskat')));
    await _run();
  }

  Future<void> _saved() async {
    final s = await showSavedGamesDialog(context, _gameKey, currentId: _sg.id);
    if (s == null || !mounted) return;
    setState(() => _load(s));
    await _run();
  }

  // ---------------------------------------------------------------- Anzeige

  String get _status {
    if (_g.over) return _sg.result ?? '';
    if (_g.announcing) return _isAi(_g.forehand) ? '$_computer sagt an …' : '${_names[_g.forehand] == 'Du' ? 'Du sagst' : '${_names[_g.forehand]} sagt'} an';
    if (_g.trickFull) return 'Stich: ${_names[_g.trickWinner]}';
    return _names[_g.turn] == 'Du' ? 'Du bist dran' : '${_names[_g.turn]} ist dran';
  }

  Widget _stack(int p, int i, double w) {
    final s = _g.stacks[p][i];
    // Vor der Ansage sind nur die ersten vier Stapel aufgedeckt.
    final covered = _g.announcing && i >= Offiziersskat.announceStacks;
    final up = s.up;
    final legal = up != null && !_isAi(p) && _g.legal(p).contains(up);
    return SizedBox(
      width: w + 6,
      height: w * 1.4 + 6,
      child: Stack(
        children: [
          if (s.down != null) Positioned(left: 6, top: 6, child: CardBack(width: w)),
          if (up != null)
            Positioned(
              left: 0,
              top: 0,
              child: covered
                  ? CardBack(width: w)
                  : GestureDetector(
                      key: Key('off-$p-$i'),
                      onTap: () => unawaited(_tap(p, up)),
                      child: Opacity(
                        opacity: !_g.announcing && _g.turn == p && !_isAi(p) && !legal && !_g.trickFull ? 0.5 : 1,
                        child: CardFace(up, width: w, hinted: legal),
                      ),
                    ),
            ),
        ],
      ),
    );
  }

  Widget _side(int p, double w) {
    // Die Trumpfwahl trifft man nach den Stapeln der unteren Reihe, deshalb stehen die ersten vier vorn.
    final rows = [const [4, 5, 6, 7], const [0, 1, 2, 3]];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '${_names[p]}${p == _g.forehand && !_g.announcing ? ' · ${_g.kind!.label}' : ''} · ${_g.augen[p]} Augen · ${_score[p]} Punkte',
          style: TextStyle(color: Colors.white, fontWeight: _g.turn == p ? FontWeight.bold : FontWeight.normal),
        ),
        for (final row in rows)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [for (final i in row) Padding(padding: const EdgeInsets.all(2), child: _stack(p, i, w))],
          ),
      ],
    );
  }

  Widget _middle(double w) {
    final choose = _g.announcing && !_isAi(_g.forehand);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(_status, key: const Key('offskat-status'), style: const TextStyle(color: Colors.white, fontSize: 16)),
        const SizedBox(height: 4),
        if (choose)
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final k in Offiziersskat.kinds)
                FilledButton.tonal(key: Key('offskat-kind-${k.name}'), onPressed: () => unawaited(_announce(k)), child: Text('${k.trumpSuit?.symbol ?? ''} ${k.label}'.trim())),
            ],
          )
        else
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [for (final c in _g.trick) Padding(padding: const EdgeInsets.all(3), child: CardFace(c, width: w))],
          ),
        if (_g.over && _ended) ...[
          Text(_g.resultText, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
          FilledButton(key: const Key('offskat-next'), onPressed: () => unawaited(_next()), child: const Text('Nächstes Spiel')),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF1B5E20),
      appBar: AppBar(
        title: const Text('Offiziersskat'),
        actions: [
          IconButton(
            key: const Key('offskat-voice'),
            tooltip: stows.skatVoice.value ? 'Sprachausgabe aus' : 'Sprachausgabe an',
            icon: Icon(stows.skatVoice.value ? Icons.record_voice_over : Icons.voice_over_off),
            onPressed: () {
              setState(() => stows.skatVoice.value = !stows.skatVoice.value);
              if (!stows.skatVoice.value) unawaited(GameVoice.stop());
            },
          ),
          PopupMenuButton<String>(
            key: const Key('offskat-menu'),
            onSelected: (v) async {
              if (v == 'new') await _newDialog();
              if (v == 'saved') await _saved();
              if (v == 'rules' && context.mounted) await showGameRules(context, _gameKey, 'Offiziersskat');
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'new', child: Text('Neue Partie …')),
              PopupMenuItem(value: 'saved', child: Text('Gemerkte Partien …')),
              PopupMenuItem(value: 'rules', child: Text('Regeln')),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            // Vier Stapel nebeneinander, oben und unten je zwei Reihen plus die Mitte.
            final w = max(28.0, min((box.maxWidth - 48) / 4.3, (box.maxHeight - 190) / (5 * 1.4 + 0.6)));
            final top = _side(1, w);
            return Center(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_vsAi) top else RotatedBox(quarterTurns: 2, child: top),
                    SizedBox(height: w * 1.4 + 70, child: _middle(w)),
                    _side(0, w),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
