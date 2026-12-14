import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/figure_images.dart';
import 'package:saber/data/games/backgammon.dart';
import 'package:saber/data/games/game_sound.dart';
import 'package:saber/data/games/game_stats.dart';
import 'package:saber/data/games/saved_games.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/ai_hand.dart';
import 'package:saber/pages/games/tumbling_die.dart';
import 'package:saber/pages/games/duel_common.dart';
import 'package:saber/pages/games/figure_image.dart';
import 'package:saber/pages/games/game_rules.dart';
import 'package:saber/pages/games/win_celebration.dart';

/// Backgammon: gegen den Computer (drei Stufen) oder zu zweit. Stein antippen, Ziel antippen; mit beiden Würfeln
/// erreichbare Ziele werden gleich mit angeboten. Ohne Doppelwürfel.
class BackgammonPage extends StatefulWidget {
  const BackgammonPage({
    super.key,
    this.ai,
    this.resumeLast = true,
    this.rollTime = const Duration(milliseconds: 1200),
    this.aiDelay = const Duration(milliseconds: 450),
    this.rng,
    this.start,
  });

  /// Computergegner (Tests setzen einen eigenen); Standard rechnet in einem eigenen Isolate.
  final Future<List<int>> Function(Map<String, dynamic> state, int level)? ai;
  final bool resumeLast;
  final Duration rollTime;
  final Duration aiDelay;
  final Random? rng;

  /// Vorgegebene Stellung (Tests); solche Partien werden nicht gemerkt und nicht neu ausgewürfelt.
  final Backgammon? start;

  @override
  State<BackgammonPage> createState() => _BackgammonPageState();
}

class _BackgammonPageState extends State<BackgammonPage> with WidgetsBindingObserver {
  late Backgammon _g;
  late SavedGame _sg;
  late final Random _rnd = widget.rng ?? Random();
  final List<String> _log = [];
  final List<BgMove> _turnMoves = [];
  Map<int, List<int>> _stacks = {};
  final List<Map<int, List<int>>> _stackHist = [];
  List<BgMove> _legal = [];
  int? _sel;
  List<int>? _hint;
  Map<int, List<BgMove>> _reach = {};
  var _rolling = false;
  var _busy = false;
  var _ended = false;
  var _disposed = false;
  var _token = 0;
  var _note = '';
  var _face = [1, 1];
  int? _hitAt;
  final _hand = AiHandController();
  var _bw = 0.0;
  int _hitSide = 0;

  bool get _human => _sg.mode != 'ai';
  int get _me => _sg.humanWhite ? 0 : 1;
  bool get _humanTurn => _human || _g.turn == _me;
  bool get _persist => widget.start == null;
  bool get _canRoll => !_ended && !_busy && !_rolling && _humanTurn && !_g.rolled && _g.winner == null;
  bool get _flipped => _sg.mode == 'pass' ? _g.turn == 1 : (_sg.mode == 'ai' && _me == 1);
  String _name(int s) => s == 0 ? _sg.p1 : _sg.p2;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final last = widget.resumeLast && _persist ? SavedGames.last('backgammon') : null;
    if (widget.start != null) {
      _sg = SavedGame(id: SavedGames.newId(), game: 'backgammon', name: 'Test', level: stows.duelLevel.value, p1: 'Weiß', p2: 'Schwarz');
      _g = widget.start!;
      _rebuildStacks();
      _legal = _g.legalMoves();
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_advance()));
    } else if (last != null) {
      _load(last);
    } else {
      _sg = SavedGame(id: SavedGames.newId(), game: 'backgammon', name: duelDefaultName('Backgammon'), level: stows.duelLevel.value, p1: 'Weiß', p2: 'Schwarz');
      _begin();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _save();
  }

  @override
  void dispose() {
    _save();
    WidgetsBinding.instance.removeObserver(this);
    _disposed = true;
    super.dispose();
  }

  void _save() {
    if (!_persist || (_log.isEmpty && !_sg.finished)) return;
    _sg.moves = List.of(_log);
    _sg.extra = {'g': _g.toJson(), 'face': _face};
    SavedGames.upsert(_sg);
  }

  void _begin() {
    _g = Backgammon.start();
    _log.clear();
    _turnMoves.clear();
    _stackHist.clear();
    _rebuildStacks();
    _sel = null;
    _hint = null;
    _reach = {};
    _hitAt = null;
    _ended = false;
    _busy = false;
    _rolling = false;
    final r = _g.opening(_rnd);
    _face = [r.$1, r.$2];
    _note = 'Eröffnungswurf: ${_name(0)} ${r.$1}, ${_name(1)} ${r.$2} – ${_name(_g.turn)} beginnt.';
    _legal = _g.legalMoves();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_advance()));
  }

  void _load(SavedGame g) {
    _sg = g;
    final x = g.extra;
    final st = x == null ? null : Backgammon.fromJson(x['g']);
    if (st == null) {
      _begin();
      return;
    }
    _g = st;
    _log
      ..clear()
      ..addAll(g.moves);
    _turnMoves.clear();
    _stackHist.clear();
    _rebuildStacks();
    _sel = null;
    _hint = null;
    _reach = {};
    _busy = false;
    _rolling = false;
    _note = '';
    final f = x?['face'];
    if (f is List && f.length == 2) _face = [for (final e in f) (e as num).toInt().clamp(1, 6).toInt()];
    _ended = g.finished || _g.winner != null;
    _legal = _g.legalMoves();
    if (!_ended) WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_advance()));
  }

  void _rebuildStacks() {
    final m = <int, List<int>>{for (var k = 0; k < 28; k++) k: <int>[]};
    var w = 0;
    var b = 15;
    for (var i = 0; i < 24; i++) {
      for (var c = 0; c < _g.count(0, i); c++) {
        m[i]!.add(w++);
      }
      for (var c = 0; c < _g.count(1, i); c++) {
        m[i]!.add(b++);
      }
    }
    for (var c = 0; c < _g.bar[0]; c++) {
      m[24]!.add(w++);
    }
    for (var c = 0; c < _g.bar[1]; c++) {
      m[25]!.add(b++);
    }
    for (var c = 0; c < _g.off[0]; c++) {
      m[26]!.add(w++);
    }
    for (var c = 0; c < _g.off[1]; c++) {
      m[27]!.add(b++);
    }
    // Steine, die in einer geladenen Stellung fehlen, bleiben unsichtbar (Stellung ist dann kein volles Spiel).
    _stacks = m;
  }

  Map<int, List<int>> _copyStacks() => {for (final e in _stacks.entries) e.key: List.of(e.value)};

  /// Ablauf: würfeln (Computer automatisch, Mensch per Antippen), ziehen, Zug beenden.
  Future<void> _advance() async {
    final token = ++_token;
    bool alive() => !_disposed && mounted && token == _token;
    while (alive()) {
      if (_g.winner != null) {
        _finish();
        return;
      }
      if (!_g.rolled) {
        if (_humanTurn) {
          setState(() => _legal = []);
          return;
        }
        await Future<void>.delayed(widget.aiDelay);
        if (!alive()) return;
        await _doRoll(token);
        continue;
      }
      final legal = _g.legalMoves();
      if (legal.isEmpty) {
        setState(() {
          _note = '${_name(_g.turn)}: kein Zug möglich.';
          _log.add('${_name(_g.turn)} ${_g.label(_g.turn, const [], _g.dice)}');
          _legal = [];
        });
        await Future<void>.delayed(widget.aiDelay * 2);
        if (!alive()) return;
        setState(() {
          _g.endTurn();
          _turnMoves.clear();
        });
        _save();
        continue;
      }
      if (_humanTurn) {
        setState(() {
          _legal = legal;
          _autoSelect();
        });
        return;
      }
      setState(() => _busy = true);
      final codes = await (widget.ai ?? bgChooseAsync)(_g.toJson(), _sg.level);
      if (!alive()) return;
      await Future<void>.delayed(widget.aiDelay);
      for (final c in codes) {
        if (!alive()) return;
        final m = BgMove.decode(c);
        if (!_g.legalMoves().contains(m)) break;
        final side = _g.turn;
        final hand = GameTempo.handOn && _hand.attached && _bw > 0;
        Offset center(int key) {
          final n = _stacks[key]?.length ?? 0;
          return _Lay(_bw, _flipped).checkerRect(key, max(0, n - 1), max(1, n)).center;
        }

        if (hand) {
          await _hand.reach(center(m.from == bgBar ? 24 + side : m.from));
          if (!alive()) return;
        }
        setState(() => _playMove(m));
        _save();
        if (hand) {
          await _hand.drag(center(m.to == bgOff ? 26 + side : m.to), GameTempo.ms(650));
          if (!alive()) return;
        }
        if (_g.winner != null || !_g.rolled) break;
        await Future<void>.delayed(widget.aiDelay);
      }
      if (!alive()) return;
      if (_hand.attached) unawaited(_hand.leave());
      setState(() {
        _busy = false;
        // Der Computer lieferte nichts Brauchbares: lieber den Zug beenden als hängen bleiben.
        if (codes.isEmpty && _g.rolled && _g.winner == null && !_humanTurn) {
          _g.endTurn();
          _turnMoves.clear();
        }
      });
    }
  }

  Future<void> _doRoll(int token) async {
    setState(() {
      _rolling = true;
      _note = '';
      _hint = null;
    });
    GameSound.play('dice');
    const steps = 14;
    for (var i = 0; i < steps; i++) {
      await Future<void>.delayed(widget.rollTime ~/ steps);
      if (_disposed || token != _token) return;
      setState(() => _face = [_rnd.nextInt(6) + 1, _rnd.nextInt(6) + 1]);
    }
    setState(() {
      _g.roll(_rnd);
      _face = [_g.dice.first, _g.dice.length == 4 ? _g.dice.first : _g.dice.last];
      _rolling = false;
      _legal = _g.legalMoves();
    });
    _save();
  }

  Future<void> _tapRoll() async {
    if (!_canRoll) return;
    final token = ++_token;
    await _doRoll(token);
    if (_disposed || token != _token) return;
    unawaited(_advance());
  }

  /// Einen Zug ausführen (Engine, Steinreihen, Ton, Zugliste). Aufruf innerhalb von setState.
  void _playMove(BgMove m) {
    final side = _g.turn;
    final dice = List.of(_g.dice);
    _stackHist.add(_copyStacks());
    final hit = _g.play(m);
    _moveChecker(m, hit, side);
    if (hit) {
      _hitAt = m.to;
      _hitSide = side;
    }
    _turnMoves.add(m);
    _note = '';
    GameSound.play('piece', volume: hit ? 0.9 : 0.55);
    _sel = null;
    _hint = null;
    _reach = {};
    if (!_g.canUndo) _stackHist.clear();
    if (_g.winner != null || _g.turn != side) {
      _log.add('${_name(side)} ${_g.label(side, _turnMoves, dice)}');
      _turnMoves.clear();
    }
    _legal = _g.legalMoves();
  }

  void _moveChecker(BgMove m, bool hit, int side) {
    final src = m.from == bgBar ? 24 + side : m.from;
    final dst = m.to == bgOff ? 26 + side : m.to;
    if (hit) {
      final victim = _stacks[dst]!.removeLast();
      _stacks[24 + (1 - side)]!.add(victim);
    }
    final id = _stacks[src]!.removeLast();
    _stacks[dst]!.add(id);
  }

  void _finish() {
    if (_ended) return;
    final w = _g.winner;
    if (w == null) return;
    _ended = true;
    final points = _g.winPoints;
    final kind = points == 3 ? 'Backgammon' : (points == 2 ? 'Gammon' : '');
    _sg.result = _human ? '${_name(w)} gewinnt' : (w == _me ? 'gewonnen' : 'verloren');
    _save();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final reason = kind.isEmpty ? 'Alle 15 Steine sind ausgespielt.' : '$kind! Alle 15 Steine sind ausgespielt, bevor der Gegner einen Stein ausspielen konnte.';
      bool? again;
      if (_human) {
        again = await showHumanEnd(context, title: '${_name(w)} gewinnt!', reason: reason, againKey: const Key('bg-again'), celebrate: true);
      } else {
        final won = w == _me;
        if (won && points >= 2) {
          final st = GameStats.parse(stows.gameStats.value);
          st.duel('bgG${_sg.level}').won++;
          stows.gameStats.value = st.toJson();
        }
        again = await showDuelEnd(
          context,
          game: 'Backgammon',
          keyPrefix: 'bg',
          outcome: won ? DuelOutcome.win : DuelOutcome.loss,
          reason: won ? '$reason Du hast gewonnen.' : '$reason Der Computer hat gewonnen.',
          againKey: const Key('bg-again'),
          level: _sg.level,
        );
      }
      if (again == true && mounted) await _newGame();
    });
  }

  // ---------- Bedienung ----------

  void _tapPoint(int key) {
    if (!_humanTurn || _busy || _rolling || _ended || !_g.rolled) return;
    final sel = _sel;
    if (sel != null && _reach.containsKey(key)) {
      unawaited(_playPath(_reach[key]!));
      return;
    }
    final from = key == 24 ? bgBar : key;
    setState(() {
      if (_legal.any((m) => m.from == from) && sel != from) {
        _sel = from;
        _hint = null;
        _reach = _computeReach(from);
      } else {
        _sel = null;
        _reach = {};
        _autoSelect();
      }
    });
  }

  /// Liegt ein Stein auf der Bar, muss er zuerst ins Spiel: gleich auswählen.
  void _autoSelect() {
    if (_g.rolled && _g.winner == null && _g.bar[_g.turn] > 0 && _legal.any((m) => m.from == bgBar)) {
      _sel = bgBar;
      _reach = _computeReach(bgBar);
    }
  }

  Map<int, List<BgMove>> _computeReach(int from) {
    final res = <int, List<BgMove>>{};
    int cost(List<BgMove> p) => p.length * 100 + p.fold<int>(0, (a, m) => a + m.die);
    void go(Backgammon st, int at, List<BgMove> path) {
      for (final m in st.legalMoves().where((m) => m.from == at)) {
        final np = [...path, m];
        final old = res[m.to];
        if (old == null || cost(np) < cost(old)) res[m.to] = np;
        if (m.to != bgOff && np.length < 4) {
          final c = st.clone();
          c.step(m);
          go(c, m.to, np);
        }
      }
    }

    go(_g.clone(), from, const []);
    return res;
  }

  Future<void> _playPath(List<BgMove> path) async {
    setState(() => _busy = true);
    final token = _token;
    for (var i = 0; i < path.length; i++) {
      if (_disposed || !mounted || token != _token) return;
      setState(() => _playMove(path[i]));
      _save();
      if (_g.winner != null || !_g.rolled) break;
      if (i < path.length - 1) await Future<void>.delayed(const Duration(milliseconds: 260));
    }
    if (_disposed || !mounted) return;
    setState(() => _busy = false);
    unawaited(_advance());
  }

  void _undo() {
    if (_busy || _rolling || _ended || !_humanTurn || !_g.canUndo || _stackHist.isEmpty) return;
    setState(() {
      _g.undo();
      _stacks = _stackHist.removeLast();
      if (_turnMoves.isNotEmpty) _turnMoves.removeLast();
      _sel = null;
      _hint = null;
      _reach = {};
      _legal = _g.legalMoves();
      _autoSelect();
    });
    _save();
  }

  void _showHint() {
    if (!_humanTurn || _busy || !_g.rolled || _ended) return;
    final mv = bgChoose(_g.clone(), 2, Random());
    if (mv.isEmpty) return;
    setState(() {
      _sel = null;
      _reach = {};
      _hint = [mv.first.from, mv.first.to];
    });
  }

  Future<void> _newGame() async {
    final o = await showNewDuelDialog(context, title: 'Backgammon', whiteLabel: 'Weiß', blackLabel: 'Schwarz');
    if (o == null || !mounted) return;
    if (!_ended) _save();
    stows.duelLevel.value = o.level;
    _token++;
    setState(() {
      _sg = SavedGame(id: SavedGames.newId(), game: 'backgammon', name: o.name, mode: o.mode, level: o.level, humanWhite: o.humanWhite, p1: o.mode == 'ai' ? 'Du' : o.p1, p2: o.mode == 'ai' ? 'Computer' : o.p2);
      _begin();
    });
  }

  Future<void> _openSaved() async {
    final g = await showSavedGamesDialog(context, 'backgammon', currentId: _sg.id);
    if (g == null || !mounted) return;
    _save();
    _token++;
    setState(() => _load(g));
  }

  String get _status {
    if (_ended) return _sg.result == null ? 'Partie beendet.' : 'Partie beendet: ${_sg.result}.';
    if (_note.isNotEmpty) return _note;
    final who = _human ? _name(_g.turn) : (_humanTurn ? 'Du' : 'Computer');
    if (!_g.rolled) return _humanTurn ? '$who: bitte würfeln (Würfel antippen).' : '$who würfelt …';
    if (!_humanTurn) return '$who zieht …';
    return '$who: ${_g.rem.length} ${_g.rem.length == 1 ? 'Zug' : 'Züge'} übrig (${_g.rem.join(', ')}).';
  }

  // ---------- Darstellung ----------

  @override
  Widget build(BuildContext context) {
    const statusStyle = TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16);
    final modeText = _human ? '2 Spieler' : duelLevelName(_sg.level);
    final canUndo = !_busy && !_rolling && !_ended && _humanTurn && _g.canUndo;
    final recent = _log.length <= 3 ? _log : _log.sublist(_log.length - 3);
    return Scaffold(
      appBar: AppBar(
        title: Text('Backgammon · $modeText'),
        actions: [
          IconButton(key: const Key('bg-hint'), tooltip: 'Tipp', icon: const Icon(Icons.lightbulb_outline), onPressed: (_humanTurn && _g.rolled && !_busy && !_ended) ? _showHint : null),
          IconButton(key: const Key('bg-undo'), tooltip: 'Zug zurück', icon: const Icon(Icons.undo), onPressed: canUndo ? _undo : null),
          PopupMenuButton<String>(
            key: const Key('bg-menu'),
            onSelected: (v) async {
              if (v == 'new') await _newGame();
              if (v == 'saved') await _openSaved();
              if (v == 'rules') await showGameRules(context, 'backgammon', 'Backgammon');
              if (v == 'resign' && !_ended && _g.winner == null && !_busy) {
                final loser = _human ? _g.turn : _me;
                _token++;
                setState(() {
                  _g.winner = 1 - loser;
                  _g.winPoints = 1;
                  _g.rolled = false;
                });
                _finish();
              }
              if (v == 'stats' && mounted) await showGameStats(context);
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'new', child: Text('Neues Spiel …')),
              PopupMenuItem(value: 'saved', child: Text('Gemerkte Partien …')),
              PopupMenuItem(value: 'rules', child: Text('Regeln')),
              PopupMenuItem(value: 'resign', child: Text('Aufgeben')),
              PopupMenuItem(value: 'stats', child: Text('Bestenliste …')),
            ],
          ),
        ],
      ),
      backgroundColor: const Color(0xFF2B2118),
      body: SafeArea(
        child: Column(
          children: [
            if (_sg.mode == 'table')
              Padding(
                padding: const EdgeInsets.all(6),
                child: RotatedBox(quarterTurns: 2, child: Text(_g.turn == 1 ? _status : '${_name(1)} wartet.', key: const Key('bg-status-top'), style: statusStyle)),
              ),
            if (_sg.mode == 'table') RotatedBox(quarterTurns: 2, child: _diceRow(top: true)),
            Expanded(
              child: LayoutBuilder(
                builder: (c, box) {
                  final w = min(box.maxWidth - 8, box.maxHeight * 14 / 11);
                  return Center(child: SizedBox(width: w, height: w * 11 / 14, child: _board(w)));
                },
              ),
            ),
            _diceRow(),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 2, 10, 4),
              child: _sg.mode == 'table' && _g.turn == 1
                  ? Text('${_name(0)} wartet.', key: const Key('bg-status'), style: statusStyle)
                  : Text(_status, key: const Key('bg-status'), style: statusStyle, textAlign: TextAlign.center),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
              child: Text(recent.isEmpty ? 'Weiß zieht von 24 nach 1, Schwarz von 1 nach 24.' : recent.join('\n'), key: const Key('bg-log'), style: const TextStyle(color: Colors.white70, fontSize: 12), textAlign: TextAlign.center),
            ),
          ],
        ),
      ),
    );
  }

  /// Welche Bildfigur der oberste Stein einer Reihe zeigt (nur bei eingelesenem Figurensatz sichtbar).
  String? _character(int key, int side, int n) {
    final white = side == 0;
    if (key >= 26) return FigureImages.bgName(white, 6);
    if (key >= 24) return FigureImages.bgName(white, 3);
    if (white) {
      if (n == 1) return FigureImages.bgName(true, 2);
      if (n >= 5) return FigureImages.bgName(true, 4);
      if (_g.rolled && _g.turn == 0 && _g.dice.length == 4) return FigureImages.bgName(true, 5);
      return FigureImages.bgName(true, 1);
    }
    if (_hitAt == key && _hitSide == 1) return FigureImages.bgName(false, 1);
    if (n == 1) return FigureImages.bgName(false, 5);
    if (n >= 5) return FigureImages.bgName(false, 4);
    return FigureImages.bgName(false, 2);
  }

  Widget _diceRow({bool top = false}) {
    final dice = _g.rolled ? _g.dice : (_rolling ? _face : const <int>[]);
    final used = _g.dice.length - _g.rem.length;
    bool isUsed(int i) {
      if (!_g.rolled) return false;
      if (_g.dice.length == 4) return i < used;
      return !_g.rem.contains(_g.dice[i]);
    }

    // Am Tisch gehört die obere Reihe Schwarz, die untere Weiß; sonst gibt es nur die untere.
    final mine = _sg.mode != 'table' || (top ? _g.turn == 1 : _g.turn == 0);
    return GestureDetector(
      key: Key(top ? 'bg-roll-top' : 'bg-roll'),
      behavior: HitTestBehavior.opaque,
      onTap: _canRoll && mine ? _tapRoll : null,
      child: SizedBox(
        height: 56,
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (dice.isEmpty && !_rolling)
                _BgDie(key: Key(top ? 'bg-die-idle-top' : 'bg-die-idle'), value: _face[0], size: 46, ring: _canRoll && mine, dim: !(_canRoll && mine)),
              if (dice.isEmpty && !_rolling) const SizedBox(width: 10),
              if (dice.isEmpty && !_rolling) _BgDie(value: _face[1], size: 46, ring: _canRoll && mine, dim: !(_canRoll && mine)),
              for (var i = 0; i < dice.length; i++) ...[
                TumblingDie(rolling: _rolling, size: dice.length == 4 ? 40 : 46, child: _BgDie(key: Key(top ? 'bg-die-top-$i' : 'bg-die-$i'), value: _rolling ? _face[i % 2] : dice[i], size: dice.length == 4 ? 40 : 46, ring: false, dim: isUsed(i))),
                const SizedBox(width: 10),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _board(double w) {
    final lay = _Lay(w, _flipped);
    _bw = w;
    final skin = BoardSkin.usable('brett_backgammon');
    final hl = <int, Color>{};
    for (final m in _legal) {
      if (_sel == null && !_busy && _humanTurn && m.from != bgBar) hl[m.from] = const Color(0x3342A5F5);
    }
    for (final k in _reach.keys) {
      if (k != bgOff) hl[k] = const Color(0x8866BB6A);
    }
    if (_sel != null && _sel != bgBar) hl[_sel!] = const Color(0x88FFEB3B);
    if (_hint != null) {
      if (_hint![0] != bgBar) hl[_hint![0]] = const Color(0x8842A5F5);
      if (_hint![1] != bgOff) hl[_hint![1]] = const Color(0x8842A5F5);
    }
    final children = <Widget>[
      if (skin) const Positioned.fill(child: BoardSkin(name: 'brett_backgammon')),
      Positioned.fill(child: CustomPaint(key: const Key('bg-board'), painter: _BoardPainter(lay, hl, _flipped ? (int i) => 24 - i : (int i) => i + 1, skin: skin))),
    ];
    // Tippflächen der 24 Punkte, der Bar und der Ablage.
    for (var i = 0; i < 24; i++) {
      final r = lay.pointRect(i);
      children.add(Positioned.fromRect(rect: r, child: GestureDetector(key: Key('bg-point-$i'), behavior: HitTestBehavior.opaque, onTap: () => _tapPoint(i))));
    }
    children.add(
      Positioned(
        left: 6 * lay.u,
        top: 0,
        width: lay.u,
        height: lay.h,
        child: GestureDetector(key: const Key('bg-bar'), behavior: HitTestBehavior.opaque, onTap: () => _tapPoint(24)),
      ),
    );
    children.add(
      Positioned(
        left: 13 * lay.u,
        top: 0,
        width: lay.u,
        height: lay.h,
        child: GestureDetector(key: const Key('bg-off-tray'), behavior: HitTestBehavior.opaque, onTap: () => _tapPoint(bgOff)),
      ),
    );
    // Steine
    final items = <(int, Rect, int, bool, String?)>[];
    for (final e in _stacks.entries) {
      for (var k = 0; k < e.value.length; k++) {
        final id = e.value[k];
        final side = id < 15 ? 0 : 1;
        final top = k == e.value.length - 1;
        items.add((id, lay.checkerRect(e.key, k, e.value.length), side, e.key >= 26, top ? _character(e.key, side, e.value.length) : null));
      }
    }
    items.sort((a, b) => a.$1.compareTo(b.$1));
    for (final it in items) {
      final r = it.$2;
      children.add(
        AnimatedPositioned(
          key: Key('bg-checker-${it.$1}'),
          duration: GameTempo.ms(650),
          curve: Curves.easeInOut,
          left: r.left,
          top: r.top,
          width: r.width,
          height: r.height,
          child: IgnorePointer(
            child: it.$5 == null
                ? _Checker(side: it.$3, flat: it.$4)
                : FigureImage(name: it.$5!, size: r.width, scale: it.$4 ? 1.6 : 1.3, alignment: it.$4 ? Alignment.bottomCenter : Alignment.center, fallback: _Checker(side: it.$3, flat: it.$4)),
          ),
        ),
      );
    }
    // Anzahl über den hohen Stapeln
    for (var i = 0; i < 24; i++) {
      final n = _stacks[i]?.length ?? 0;
      if (n > 5) {
        final r = lay.checkerRect(i, n - 1, n);
        children.add(
          Positioned.fromRect(
            rect: r,
            child: IgnorePointer(
              child: Center(child: Text('$n', key: Key('bg-count-$i'), style: TextStyle(color: (_stacks[i]!.last < 15) ? Colors.black87 : Colors.white, fontWeight: FontWeight.bold, fontSize: lay.u * 0.5))),
            ),
          ),
        );
      }
    }
    children.add(Positioned.fill(child: AiHandOverlay(controller: _hand)));
    return Stack(clipBehavior: Clip.none, children: children);
  }
}

/// Maße und Lage der Felder; [flipped] spiegelt oben/unten (Schwarz sitzt unten).
class _Lay {
  _Lay(double w, this.flipped)
    : u = w / 14,
      h = 11 * (w / 14),
      d = 0.92 * (w / 14),
      ph = 4.9 * (w / 14);

  final double u;
  final double h;
  final double d;
  final double ph;
  final bool flipped;

  bool isTop(int idx) {
    final lower = idx + 1 <= 12;
    return flipped ? lower : !lower;
  }

  int slot(int idx) => idx + 1 <= 12 ? 12 - (idx + 1) : (idx + 1) - 13;

  double slotX(int idx) {
    final s = slot(idx);
    return (s < 6 ? s : s + 1) * u;
  }

  Rect pointRect(int idx) => Rect.fromLTWH(slotX(idx), isTop(idx) ? 0 : h - ph, u, ph);

  /// Lage des [k]-ten Steins von [n] auf Reihe [key] (0..23 Punkte, 24/25 Bar, 26/27 Ablage).
  Rect checkerRect(int key, int k, int n) {
    if (key < 24) {
      final step = n <= 5 ? d : (ph - d) / (n - 1);
      final x = slotX(key) + (u - d) / 2;
      final y = isTop(key) ? k * step : h - d - k * step;
      return Rect.fromLTWH(x, y, d, d);
    }
    if (key < 26) {
      final side = key - 24;
      final upper = side == 0 ? flipped : !flipped;
      final step = n <= 4 ? d : (h / 2 - 0.3 * u - d) / (n - 1);
      final x = 6 * u + (u - d) / 2;
      final y = upper ? h / 2 - 0.15 * u - d - k * step : h / 2 + 0.15 * u + k * step;
      return Rect.fromLTWH(x, y, d, d);
    }
    final side = key - 26;
    final upper = side == 0 ? flipped : !flipped;
    final t = 0.3 * u;
    final y = upper ? 1 + k * (t + 1) : h - t - 1 - k * (t + 1);
    return Rect.fromLTWH(13 * u + 0.05 * u, y, 0.9 * u, t);
  }
}

class _BoardPainter extends CustomPainter {
  _BoardPainter(this.lay, this.hl, this.numberOf, {this.skin = false});

  final bool skin;

  final _Lay lay;
  final Map<int, Color> hl;
  final int Function(int idx) numberOf;

  @override
  void paint(Canvas canvas, Size size) {
    final u = lay.u;
    if (!skin) {
      canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(u * 0.25)), Paint()..color = const Color(0xFF6B4A2B));
      canvas.drawRect(Rect.fromLTWH(6 * u, 0, u, lay.h), Paint()..color = const Color(0xFF3F2A17));
      canvas.drawRect(Rect.fromLTWH(13 * u, 0, u, lay.h), Paint()..color = const Color(0xFF3F2A17));
      canvas.drawRect(Rect.fromLTWH(13 * u + u * 0.04, u * 0.04, u * 0.92, lay.h - u * 0.08), Paint()..color = const Color(0xFF5A3C20));
    }
    for (var i = 0; i < 24; i++) {
      final r = lay.pointRect(i);
      final top = lay.isTop(i);
      final path = Path()
        ..moveTo(r.left + u * 0.04, top ? r.top : r.bottom)
        ..lineTo(r.right - u * 0.04, top ? r.top : r.bottom)
        ..lineTo(r.center.dx, top ? r.bottom : r.top)
        ..close();
      if (!skin) canvas.drawPath(path, Paint()..color = i.isEven ? const Color(0xFFD7B98B) : const Color(0xFF8A2F25));
      final c = hl[i];
      if (c != null) canvas.drawPath(path, Paint()..color = c);
      final tp = TextPainter(
        text: TextSpan(text: '${numberOf(i)}', style: TextStyle(color: Colors.white70, fontSize: max(8, u * 0.32))),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(r.center.dx - tp.width / 2, top ? r.bottom + 1 : r.top - tp.height - 1));
    }
  }

  @override
  bool shouldRepaint(_BoardPainter old) => true;
}

class _Checker extends StatelessWidget {
  const _Checker({required this.side, required this.flat});

  final int side;
  final bool flat;

  @override
  Widget build(BuildContext context) {
    final base = side == 0 ? const Color(0xFFF4EBD8) : const Color(0xFF2A2A2E);
    return Container(
      key: Key('bg-chk-$side${flat ? 'f' : ''}'),
      decoration: BoxDecoration(
        shape: flat ? BoxShape.rectangle : BoxShape.circle,
        borderRadius: flat ? BorderRadius.circular(3) : null,
        gradient: RadialGradient(colors: [Color.lerp(base, Colors.white, 0.35)!, base, Color.lerp(base, Colors.black, 0.3)!], stops: const [0, 0.6, 1], center: const Alignment(-0.3, -0.3)),
        border: Border.all(color: side == 0 ? Colors.brown.shade700 : Colors.white38, width: 1.4),
        boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 2, offset: Offset(1, 1))],
      ),
    );
  }
}

class _BgDie extends StatelessWidget {
  const _BgDie({super.key, required this.value, required this.size, required this.ring, required this.dim});

  final int value;
  final double size;
  final bool ring;
  final bool dim;

  static const _layout = <int, List<(int, int)>>{
    1: [(1, 1)],
    2: [(0, 0), (2, 2)],
    3: [(0, 0), (1, 1), (2, 2)],
    4: [(0, 0), (2, 0), (0, 2), (2, 2)],
    5: [(0, 0), (2, 0), (1, 1), (0, 2), (2, 2)],
    6: [(0, 0), (2, 0), (0, 1), (2, 1), (0, 2), (2, 2)],
  };

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: dim ? 0.3 : 1,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: const Color(0xFFFFFDF5),
          borderRadius: BorderRadius.circular(size * 0.18),
          border: Border.all(color: ring ? Colors.amber : Colors.brown.shade700, width: ring ? 4 : 2),
          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 5, offset: Offset(2, 3))],
        ),
        child: CustomPaint(painter: _Pips(value)),
      ),
    );
  }
}

class _Pips extends CustomPainter {
  _Pips(this.value);

  final int value;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xFF222222);
    final w = size.width;
    for (final p in _BgDie._layout[value.clamp(1, 6)]!) {
      canvas.drawCircle(Offset(w * (0.24 + 0.26 * p.$1), w * (0.24 + 0.26 * p.$2)), w * 0.075, paint);
    }
  }

  @override
  bool shouldRepaint(_Pips old) => old.value != value;
}
