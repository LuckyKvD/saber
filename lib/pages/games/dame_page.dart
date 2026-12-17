import 'dart:async';
import 'package:saber/components/scroll_actions.dart';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/figure_images.dart';
import 'package:saber/pages/games/figure_image.dart';
import 'package:saber/data/games/checkers.dart';
import 'package:saber/data/games/game_sound.dart';
import 'package:saber/data/games/saved_games.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/ai_hand.dart';
import 'package:saber/pages/games/board_view.dart';
import 'package:saber/pages/games/duel_common.dart';
import 'package:saber/pages/games/game_rules.dart';
import 'package:saber/pages/games/move_list.dart';
import 'package:saber/pages/games/win_celebration.dart';

/// Deutsche Dame: gegen den Computer oder zu zweit; Schlagzwang, fliegende Dame, Männer schlagen auch rückwärts.
/// Die Partie wird nach jedem Zug gemerkt und beim nächsten Öffnen fortgesetzt.
class DamePage extends StatefulWidget {
  const DamePage({super.key, this.ai, this.resumeLast = true});

  /// Computergegner (Tests setzen einen eigenen); Standard rechnet in einem eigenen Isolate.
  final Future<List<int>?> Function(List<int> board, int side, int level)? ai;

  /// Zuletzt offene Partie wieder aufnehmen.
  final bool resumeLast;

  @override
  State<DamePage> createState() => _DamePageState();
}

class _DamePageState extends State<DamePage> with WidgetsBindingObserver {
  late Checkers _g;
  late SavedGame _sg;
  final List<Checkers> _history = [];
  final List<String> _labels = [];
  final List<String> _saves = [];
  List<CMove> _legal = [];
  final List<int> _path = [];
  List<int>? _last;
  List<int>? _hint;
  int? _hideSq;
  final _hand = AiHandController();
  var _thinking = false;
  var _ended = false;
  var _disposed = false;

  Future<List<int>?> _ai(List<int> b, int side, int level) => (widget.ai ?? checkersBestMoveAsync)(b, side, level);

  bool get _human => _sg.mode != 'ai';
  int get _me => _sg.humanWhite ? 0 : 1;
  bool _mine(int side) => _human || side == _me;
  bool get _myTurn => !_ended && !_thinking && _mine(_g.side);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final last = widget.resumeLast ? SavedGames.last('dame') : null;
    if (last != null) {
      _load(last);
    } else {
      _sg = SavedGame(id: SavedGames.newId(), game: 'dame', name: duelDefaultName('Dame'), level: stows.duelLevel.value);
      _start();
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
    if (_saves.isEmpty && !_sg.finished) return;
    _sg.moves = List.of(_saves);
    SavedGames.upsert(_sg);
  }

  void _start() {
    _g = Checkers.start()..trackHistory = true;
    _history.clear();
    _labels.clear();
    _saves.clear();
    _legal = _g.legalMoves();
    _path.clear();
    _last = null;
    _hint = null;
    _ended = false;
    _thinking = false;
    if (!_mine(_g.side)) WidgetsBinding.instance.addPostFrameCallback((_) => _aiMove());
  }

  void _load(SavedGame g) {
    _sg = g;
    _start();
    for (final text in g.moves) {
      final path = text.split('>').map(int.tryParse).whereType<int>().toList();
      final m = _legal.where((e) => _samePath(e.path, path)).firstOrNull;
      if (m == null) break;
      _commit(m, sound: false);
    }
    if (g.finished) {
      _ended = true;
    } else if (!_mine(_g.side)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _aiMove());
    }
  }

  void _commit(CMove m, {bool sound = true}) {
    _history.add(_g.clone()..trackHistory = false);
    _labels.add(m.path.map((s) => '${'abcdefgh'[s & 7]}${(s >> 3) + 1}').join(m.isCapture ? ':' : '-'));
    _saves.add(m.path.join('>'));
    if (sound) GameSound.play('piece', volume: m.isCapture ? 0.8 : 0.55);
    _g.apply(m);
    _last = [m.from, m.to];
    _path.clear();
    _hint = null;
    _legal = _g.legalMoves();
  }

  Future<void> _aiMove() async {
    if (_disposed || _ended || _mine(_g.side) || _thinking) return;
    setState(() => _thinking = true);
    final path = await _ai(List.of(_g.b), _g.side, _sg.level);
    if (_disposed) return;
    final m = path == null ? null : _legal.where((e) => _samePath(e.path, path)).firstOrNull;
    final hand = m != null && GameTempo.handOn && _hand.attached;
    if (hand) {
      final flipped = _flippedNow;
      final cell = _hand.size.width / 8;
      Offset c(int sq) => Offset(((flipped ? 7 - (sq & 7) : (sq & 7)) + 0.5) * cell, ((flipped ? (sq >> 3) : 7 - (sq >> 3)) + 0.5) * cell);
      await _hand.reach(c(m.from));
      if (_disposed) return;
      final ghost = SizedBox(width: cell, height: cell, child: _piece(_g.b[m.from], cell, m.from));
      setState(() => _hideSq = m.from);
      for (final sq in m.path.skip(1)) {
        await _hand.drag(c(sq), GameTempo.ms(650), ghost: ghost, ghostSize: cell);
        if (_disposed) return;
      }
    }
    setState(() {
      _thinking = false;
      _hideSq = null;
      if (m != null) _commit(m);
    });
    if (hand) unawaited(_hand.leave());
    _save();
    _checkEnd();
  }

  static bool _samePath(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  bool get _flippedNow => _sg.mode == 'pass' ? _g.side == 1 : (_sg.mode == 'ai' ? !_sg.humanWhite : false);

  String _name(int side) => side == 0 ? _sg.p1 : _sg.p2;

  void _checkEnd() {
    if (_ended || _disposed) return;
    final r = _g.result();
    if (r == CheckersResult.ongoing) return;
    if (r == CheckersResult.draw) {
      _finish(null, 'Remis: dreimal dieselbe Stellung oder zu lange ohne Fortschritt.');
    } else {
      final w = r == CheckersResult.whiteWins ? 0 : 1;
      _finish(w, '${_name(1 - w)} kann nicht mehr ziehen.');
    }
  }

  /// Partie beenden: [winner] ist die Seite des Siegers, null = Remis.
  void _finish(int? winner, String reason) {
    if (_ended) return;
    _ended = true;
    _sg.result = winner == null ? 'Remis' : (_human ? '${_name(winner)} gewinnt' : (winner == _me ? 'gewonnen' : 'verloren'));
    _save();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      bool? again;
      if (_human) {
        again = await showHumanEnd(context, title: winner == null ? 'Remis' : '${_name(winner)} gewinnt!', reason: reason, againKey: const Key('dame-again'), celebrate: winner != null);
      } else {
        final o = winner == null ? DuelOutcome.draw : (winner == _me ? DuelOutcome.win : DuelOutcome.loss);
        again = await showDuelEnd(context, game: 'Dame', keyPrefix: 'dame', outcome: o, reason: winner == null ? reason : (o == DuelOutcome.win ? 'Der Computer kann nicht mehr ziehen.' : 'Du kannst nicht mehr ziehen.'), againKey: const Key('dame-again'), level: _sg.level);
      }
      if (again == true && mounted) await _newGame();
    });
  }

  /// Züge, die mit dem bisher gewählten Weg beginnen.
  List<CMove> get _matching => _legal.where((m) => m.path.length >= _path.length && [for (var i = 0; i < _path.length; i++) m.path[i]].toString() == _path.toString()).toList();

  /// Mögliche nächste Felder.
  Set<int> get _targets {
    if (_path.isEmpty) return {};
    return {for (final m in _matching) if (m.path.length > _path.length) m.path[_path.length]};
  }

  void _pick(int sq) {
    if (!_myTurn) return;
    if (_legal.any((m) => m.from == sq)) {
      setState(() {
        _path
          ..clear()
          ..add(sq);
        _hint = null;
      });
    }
  }

  void _tap(int sq) {
    if (!_myTurn) return;
    if (_path.isNotEmpty && _targets.contains(sq)) {
      _step(sq);
      return;
    }
    setState(() {
      _hint = null;
      _path.clear();
      if (_legal.any((m) => m.from == sq)) _path.add(sq);
    });
  }

  void _drop(int from, int to) {
    if (!_myTurn) return;
    if (_path.isEmpty || _path.first != from) _pick(from);
    if (_path.isNotEmpty && _targets.contains(to)) {
      _step(to);
    } else {
      setState(_path.clear);
    }
  }

  void _step(int sq) {
    setState(() {
      _path.add(sq);
      final done = _matching.where((m) => m.path.length == _path.length).toList();
      final longer = _matching.any((m) => m.path.length > _path.length);
      if (done.isNotEmpty && !longer) _commit(done.first);
    });
    if (_path.isEmpty) {
      _save();
      _checkEnd();
      if (!_ended && !_mine(_g.side)) unawaited(_aiMove());
    }
  }

  void _undo() {
    if (_thinking || _history.isEmpty) return;
    setState(() {
      // Gegen den Computer: meinen letzten Zug und seine Antwort zurücknehmen; zu zweit nur den letzten Zug.
      final steps = (!_human && _g.side == _me && _history.length >= 2) ? 2 : 1;
      for (var i = 0; i < steps && _history.isNotEmpty; i++) {
        _g = _history.removeLast()..trackHistory = true;
        _labels.removeLast();
        _saves.removeLast();
      }
      _ended = false;
      _sg.result = null;
      _path.clear();
      _hint = null;
      _legal = _g.legalMoves();
      _last = null;
    });
    _save();
    if (!_ended && !_mine(_g.side)) unawaited(_aiMove());
  }

  Future<void> _showHint() async {
    if (!_myTurn) return;
    final path = await _ai(List.of(_g.b), _g.side, 2);
    if (!mounted || path == null) return;
    setState(() => _hint = [path.first, path[1]]);
  }

  Future<void> _newGame() async {
    final o = await showNewDuelDialog(context, title: 'Dame', whiteLabel: 'Weiß', blackLabel: 'Schwarz');
    if (o == null || !mounted) return;
    if (!_ended) _save();
    stows.duelLevel.value = o.level;
    setState(() {
      _sg = SavedGame(id: SavedGames.newId(), game: 'dame', name: o.name, mode: o.mode, level: o.level, humanWhite: o.humanWhite, p1: o.mode == 'ai' ? 'Du' : o.p1, p2: o.mode == 'ai' ? 'Computer' : o.p2);
      _start();
    });
  }

  Future<void> _openSaved() async {
    final g = await showSavedGamesDialog(context, 'dame', currentId: _sg.id);
    if (g == null || !mounted) return;
    _save();
    setState(() => _load(g));
  }

  Future<void> _draw() async {
    final ok = await showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Remis vereinbaren?'),
        content: const Text('Sind beide Spieler einverstanden?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Nein')),
          FilledButton(key: const Key('dame-draw-ok'), onPressed: () => Navigator.pop(c, true), child: const Text('Ja, Remis')),
        ],
      ),
    );
    if (ok == true) _finish(null, 'Remis vereinbart.');
  }

  String _statusFor(int side) {
    if (_ended) return 'Partie beendet.';
    if (_g.side != side) return '';
    if (_thinking) return 'Computer überlegt …';
    final who = _human ? '${_name(side)}, du' : 'Du';
    final must = _legal.isNotEmpty && _legal.first.isCapture;
    return must ? '$who bist dran – Schlagzwang!' : '$who bist dran.';
  }

  Widget _piece(int p, double cell, int sq) {
    final white = p == 1 || p == 2;
    final w = FigureImage(name: FigureImages.dameName(white, king: p == 2 || p == 4, variant: sq), size: cell, scale: 1.3, fallback: _pieceBase(p, cell));
    return _sg.mode == 'table' && !(p == 1 || p == 2) ? RotatedBox(quarterTurns: 2, child: w) : w;
  }

  Widget _pieceBase(int p, double cell) {
    final white = p == 1 || p == 2;
    final king = p == 2 || p == 4;
    final d = cell * 0.78;
    return SizedBox(
      width: cell,
      height: cell,
      child: Center(
        child: Container(
          width: d,
          height: d,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(colors: white ? const [Color(0xFFFFFFFF), Color(0xFFD9CDB5)] : const [Color(0xFF5A4636), Color(0xFF1C1410)], center: const Alignment(-0.3, -0.3)),
            border: Border.all(color: white ? const Color(0xFF8A7A5A) : Colors.black, width: 2),
            boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 3, offset: Offset(1, 2))],
          ),
          child: king ? Center(child: Icon(Icons.star_rounded, size: d * 0.7, color: white ? const Color(0xFF8A6A1A) : const Color(0xFFE0B84A))) : null,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final marks = <int, Color>{};
    if (_last != null) {
      for (final s in _last!) {
        marks[s] = const Color(0x66FFEB3B);
      }
    }
    if (_hint != null) {
      for (final s in _hint!) {
        marks[s] = const Color(0x8842A5F5);
      }
    }
    // Pflicht: Steine, die schlagen müssen, werden grün unterlegt.
    final mustCapture = _legal.isNotEmpty && _legal.first.isCapture;
    if (_myTurn && mustCapture && _path.isEmpty) {
      for (final m in _legal) {
        marks[m.from] = const Color(0x5566BB6A);
      }
    }
    for (final s in _path) {
      marks[s] = const Color(0x8866BB6A);
    }
    final flipped = _flippedNow;
    const statusStyle = TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16);
    final modeText = _human ? '2 Spieler' : duelLevelName(_sg.level);
    return Scaffold(
      appBar: AppBar(
        title: Text('Dame · $modeText'),
        actions: [ScrollActions(children: [
          IconButton(key: const Key('dame-hint'), tooltip: 'Tipp', icon: const Icon(Icons.lightbulb_outline), onPressed: _myTurn ? _showHint : null),
          IconButton(key: const Key('dame-undo'), tooltip: 'Zug zurück', icon: const Icon(Icons.undo), onPressed: (!_thinking && _history.isNotEmpty) ? _undo : null),
          PopupMenuButton<String>(
            key: const Key('dame-menu'),
            onSelected: (v) async {
              if (v == 'new') await _newGame();
              if (v == 'saved') await _openSaved();
              if (v == 'rules') await showGameRules(context, 'dame', 'Dame');
              if (v == 'draw') await _draw();
              if (v == 'resign' && !_ended && !_thinking) {
                final loser = _human ? _g.side : _me;
                _finish(1 - loser, _human ? '${_name(loser)} gibt auf.' : 'Du hast aufgegeben.');
              }
              if (v == 'stats' && mounted) await showGameStats(context);
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'new', child: Text('Neues Spiel …')),
              const PopupMenuItem(value: 'saved', child: Text('Gemerkte Partien …')),
              const PopupMenuItem(value: 'rules', child: Text('Regeln')),
              if (_human) const PopupMenuItem(value: 'draw', child: Text('Remis vereinbaren')),
              const PopupMenuItem(value: 'resign', child: Text('Aufgeben')),
              const PopupMenuItem(value: 'stats', child: Text('Bestenliste …')),
            ],
          ),
        ])],
      ),
      backgroundColor: const Color(0xFF2B2118),
      body: SafeArea(
        child: Column(
          children: [
            if (_sg.mode == 'table')
              Padding(
                padding: const EdgeInsets.all(6),
                child: RotatedBox(quarterTurns: 2, child: Text(_statusFor(1), key: const Key('dame-status-top'), style: statusStyle)),
              )
            else
              Padding(
                padding: const EdgeInsets.all(10),
                child: Text(_statusFor(_human ? _g.side : _me), key: const Key('dame-status'), style: statusStyle),
              ),
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: BoardFrame(
                    skinName: 'brett_dame',
                    child: Stack(children: [
                    BoardView(
                    skin: BoardSkin.usable('brett_dame'),
                    flipped: flipped,
                    marks: marks,
                    dots: _targets,
                    pieceAt: (sq, cell) => (_g.b[sq] == 0 || sq == _hideSq) ? null : _piece(_g.b[sq], cell, sq),
                    canDrag: (sq) => _myTurn && _legal.any((m) => m.from == sq),
                    onTap: _tap,
                    onPick: _pick,
                    onMove: _drop,
                    ),
                    Positioned.fill(child: AiHandOverlay(controller: _hand)),
                  ]),
                  ),
                ),
              ),
            ),
            if (_sg.mode == 'table')
              Padding(
                padding: const EdgeInsets.all(6),
                child: Text(_statusFor(0), key: const Key('dame-status'), style: statusStyle),
              ),
            MoveList(moves: _labels, whiteName: _sg.p1, blackName: _sg.p2),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text('Weiß ${_g.whiteCount} · Schwarz ${_g.blackCount}', style: const TextStyle(color: Colors.white70)),
            ),
          ],
        ),
      ),
    );
  }
}
