import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/games/checkers.dart';
import 'package:saber/data/games/game_sound.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/board_view.dart';
import 'package:saber/pages/games/duel_common.dart';
import 'package:saber/pages/games/move_list.dart';
import 'package:saber/pages/games/win_celebration.dart';

/// Deutsche Dame gegen den Computer: Schlagzwang, fliegende Dame, Männer schlagen auch rückwärts.
class DamePage extends StatefulWidget {
  const DamePage({super.key, this.ai});

  /// Computergegner (Tests setzen einen eigenen); Standard rechnet in einem eigenen Isolate.
  final Future<List<int>?> Function(List<int> board, int side, int level)? ai;

  @override
  State<DamePage> createState() => _DamePageState();
}

class _DamePageState extends State<DamePage> {
  late Checkers _g;
  final List<Checkers> _history = [];
  var _humanWhite = true;
  final List<String> _labels = [];
  List<CMove> _legal = [];
  final List<int> _path = [];
  List<int>? _last;
  List<int>? _hint;
  var _thinking = false;
  var _ended = false;
  var _disposed = false;

  Future<List<int>?> _ai(List<int> b, int side, int level) => (widget.ai ?? checkersBestMoveAsync)(b, side, level);

  int get _me => _humanWhite ? 0 : 1;

  @override
  void initState() {
    super.initState();
    _new();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _new() {
    _g = Checkers.start()..trackHistory = true;
    _history.clear();
    _labels.clear();
    _legal = _g.legalMoves();
    _path.clear();
    _last = null;
    _hint = null;
    _ended = false;
    _thinking = false;
    if (_g.side != _me) WidgetsBinding.instance.addPostFrameCallback((_) => _aiMove());
  }

  bool get _myTurn => !_ended && !_thinking && _g.side == _me;

  void _commit(CMove m) {
    _history.add(_g.clone()..trackHistory = false);
    _labels.add(m.path.map((s) => '${'abcdefgh'[s & 7]}${(s >> 3) + 1}').join(m.isCapture ? ':' : '-'));
    GameSound.play('piece', volume: m.isCapture ? 0.8 : 0.55);
    _g.apply(m);
    _last = [m.from, m.to];
    _path.clear();
    _hint = null;
    _legal = _g.legalMoves();
  }

  Future<void> _aiMove() async {
    if (_disposed || _ended || _g.side == _me || _thinking) return;
    setState(() => _thinking = true);
    final path = await _ai(List.of(_g.b), _g.side, stows.duelLevel.value);
    if (_disposed) return;
    setState(() {
      _thinking = false;
      if (path != null) {
        final m = _legal.where((e) => _samePath(e.path, path)).firstOrNull;
        if (m != null) _commit(m);
      }
    });
    _checkEnd();
  }

  static bool _samePath(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _checkEnd() {
    if (_ended || _disposed) return;
    final r = _g.result();
    if (r == CheckersResult.ongoing) return;
    _ended = true;
    final DuelOutcome o;
    final String reason;
    if (r == CheckersResult.draw) {
      o = DuelOutcome.draw;
      reason = 'Remis: zu lange ohne Fortschritt oder dreimal dieselbe Stellung.';
    } else {
      final iWin = (r == CheckersResult.whiteWins) == _humanWhite;
      o = iWin ? DuelOutcome.win : DuelOutcome.loss;
      reason = iWin ? 'Der Computer kann nicht mehr ziehen.' : 'Du kannst nicht mehr ziehen.';
    }
    _finish(o, reason);
  }

  void _finish(DuelOutcome o, String reason) {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final again = await showDuelEnd(context, game: 'Dame', keyPrefix: 'dame', outcome: o, reason: reason, againKey: const Key('dame-again'));
      if (again == true && mounted) setState(_new);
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
    _checkEnd();
    if (!_ended && _g.side != _me && _path.isEmpty) unawaited(_aiMove());
  }

  void _undo() {
    if (_thinking || _history.isEmpty) return;
    setState(() {
      // Meinen letzten Zug und die Antwort des Computers zurücknehmen.
      final steps = _g.side == _me ? 2 : 1;
      for (var i = 0; i < steps && _history.isNotEmpty; i++) {
        _g = _history.removeLast()..trackHistory = true;
        _labels.removeLast();
      }
      _ended = false;
      _path.clear();
      _hint = null;
      _legal = _g.legalMoves();
      _last = null;
    });
  }

  Future<void> _showHint() async {
    if (!_myTurn) return;
    final path = await _ai(List.of(_g.b), _g.side, 2);
    if (!mounted || path == null) return;
    setState(() => _hint = [path.first, path[1]]);
  }

  Widget _piece(int p, double cell) {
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
          child: king ? Center(child: Text('♛︎', style: TextStyle(fontSize: d * 0.6, color: white ? const Color(0xFF8A6A1A) : const Color(0xFFE0B84A)))) : null,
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
    // Pflicht: Steine, die ziehen dürfen, werden grün unterlegt, wenn geschlagen werden muss.
    final mustCapture = _legal.isNotEmpty && _legal.first.isCapture;
    if (_myTurn && mustCapture && _path.isEmpty) {
      for (final m in _legal) {
        marks[m.from] = const Color(0x5566BB6A);
      }
    }
    for (final s in _path) {
      marks[s] = const Color(0x8866BB6A);
    }
    final status = _ended
        ? 'Partie beendet.'
        : _thinking
        ? 'Computer überlegt …'
        : _g.side == _me
        ? (mustCapture ? 'Du bist dran – Schlagzwang!' : 'Du bist dran.')
        : '';
    return Scaffold(
      appBar: AppBar(
        title: Text('Dame · ${duelLevelName(stows.duelLevel.value)}'),
        actions: [
          IconButton(key: const Key('dame-hint'), tooltip: 'Tipp', icon: const Icon(Icons.lightbulb_outline), onPressed: _myTurn ? _showHint : null),
          IconButton(key: const Key('dame-undo'), tooltip: 'Zug zurück', icon: const Icon(Icons.undo), onPressed: (!_thinking && _history.isNotEmpty) ? _undo : null),
          PopupMenuButton<String>(
            key: const Key('dame-menu'),
            onSelected: (v) async {
              if (v == 'new') setState(_new);
              if (v.startsWith('level')) {
                stows.duelLevel.value = int.parse(v.substring(5));
                setState(_new);
              }
              if (v == 'side') {
                _humanWhite = !_humanWhite;
                setState(_new);
              }
              if (v == 'resign' && !_ended && !_thinking) {
                _ended = true;
                _finish(DuelOutcome.loss, 'Du hast aufgegeben.');
              }
              if (v == 'stats') await showGameStats(context);
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'new', child: Text('Neues Spiel')),
              ...duelLevelItems(),
              PopupMenuItem(value: 'side', child: Text(_humanWhite ? 'Mit Schwarz spielen (neues Spiel)' : 'Mit Weiß spielen (neues Spiel)')),
              const PopupMenuItem(value: 'resign', child: Text('Aufgeben')),
              const PopupMenuItem(value: 'stats', child: Text('Bestenliste …')),
            ],
          ),
        ],
      ),
      backgroundColor: const Color(0xFF2B2118),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(10),
              child: Text(status, key: const Key('dame-status'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
            ),
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: BoardView(
                    flipped: !_humanWhite,
                    marks: marks,
                    dots: _targets,
                    pieceAt: (sq, cell) => _g.b[sq] == 0 ? null : _piece(_g.b[sq], cell),
                    canDrag: (sq) => _myTurn && _legal.any((m) => m.from == sq),
                    onTap: _tap,
                    onPick: _pick,
                    onMove: _drop,
                  ),
                ),
              ),
            ),
            MoveList(moves: _labels),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Text('Weiß ${_g.whiteCount} · Schwarz ${_g.blackCount}', style: const TextStyle(color: Colors.white70)),
            ),
          ],
        ),
      ),
    );
  }
}
