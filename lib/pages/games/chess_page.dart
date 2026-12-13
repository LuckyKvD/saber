import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/games/chess.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/board_view.dart';
import 'package:saber/pages/games/duel_common.dart';
import 'package:saber/pages/games/win_celebration.dart';

/// Schach gegen den Computer: Figuren ziehen oder Feld antippen, dann Ziel antippen.
class ChessPage extends StatefulWidget {
  const ChessPage({super.key, this.ai, this.fen});

  /// Computergegner (Tests setzen einen eigenen); Standard rechnet in einem eigenen Isolate.
  final Future<String?> Function(String fen, int level)? ai;

  /// Startstellung (Tests).
  final String? fen;

  @override
  State<ChessPage> createState() => _ChessPageState();
}

class _ChessPageState extends State<ChessPage> {
  late Chess _g;
  var _humanWhite = true;
  int? _sel;
  List<int> _legal = [];
  int? _last;
  List<int>? _hint;
  var _thinking = false;
  var _ended = false;
  var _disposed = false;

  Future<String?> _ai(String fen, int level) => (widget.ai ?? chessBestMoveAsync)(fen, level);

  int get _me => _humanWhite ? 0 : 1;

  @override
  void initState() {
    super.initState();
    // ignore: avoid_print
    print('CP init');
    _new();
    // ignore: avoid_print
    print('CP init done');
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _new() {
    _g = widget.fen == null ? Chess.start() : Chess.fromFen(widget.fen!);
    _g.trackHistory = true;
    _sel = null;
    _legal = _g.legalMoves();
    _last = null;
    _hint = null;
    _ended = false;
    _thinking = false;
    if (_g.side != _me) WidgetsBinding.instance.addPostFrameCallback((_) => _aiMove());
  }

  Future<void> _aiMove() async {
    if (_disposed || _ended || _g.side == _me || _thinking) return;
    setState(() => _thinking = true);
    final uci = await _ai(_g.toFen(), stows.duelLevel.value);
    if (_disposed) return;
    final m = uci == null ? null : _g.moveFromUci(uci);
    setState(() {
      _thinking = false;
      if (m != null) {
        _g.makeMove(m);
        _last = m;
        _legal = _g.legalMoves();
      }
    });
    _checkEnd();
  }

  void _checkEnd() {
    if (_ended || _disposed) return;
    final r = _g.result();
    if (r == ChessResult.ongoing) return;
    _ended = true;
    late final DuelOutcome o;
    late final String reason;
    switch (r) {
      case ChessResult.checkmate:
        // Der Spieler am Zug ist matt.
        o = _g.side == _me ? DuelOutcome.loss : DuelOutcome.win;
        reason = o == DuelOutcome.win ? 'Schachmatt! Du hast den König gefangen.' : 'Schachmatt – dein König ist gefangen.';
      case ChessResult.stalemate:
        o = DuelOutcome.draw;
        reason = 'Patt: Der Spieler am Zug kann nicht ziehen, steht aber nicht im Schach.';
      case ChessResult.drawFifty:
        o = DuelOutcome.draw;
        reason = 'Remis nach der 50-Züge-Regel.';
      case ChessResult.drawMaterial:
        o = DuelOutcome.draw;
        reason = 'Remis: Zu wenig Material zum Mattsetzen.';
      case ChessResult.drawRepetition:
        o = DuelOutcome.draw;
        reason = 'Remis durch dreifache Stellungswiederholung.';
      case ChessResult.ongoing:
        return;
    }
    _finish(o, reason);
  }

  void _finish(DuelOutcome o, String reason) {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final again = await showDuelEnd(context, game: 'Schach', keyPrefix: 'schach', outcome: o, reason: reason, againKey: const Key('chess-again'));
      if (again == true && mounted) setState(_new);
    });
  }

  bool get _myTurn => !_ended && !_thinking && _g.side == _me;

  void _pick(int sq) {
    if (!_myTurn) return;
    final p = _g.b[sq];
    if (p != 0 && (p >> 3) == _me && _legal.any((m) => moveFrom(m) == sq)) {
      setState(() {
        _sel = sq;
        _hint = null;
      });
    }
  }

  void _tap(int sq) {
    if (!_myTurn) return;
    final s = _sel;
    if (s != null && s != sq && _legal.any((m) => moveFrom(m) == s && moveTo(m) == sq)) {
      unawaited(_play(s, sq));
      return;
    }
    final p = _g.b[sq];
    setState(() {
      _hint = null;
      _sel = (p != 0 && (p >> 3) == _me && _legal.any((m) => moveFrom(m) == sq) && sq != s) ? sq : null;
    });
  }

  void _drop(int from, int to) {
    if (!_myTurn) return;
    if (_legal.any((m) => moveFrom(m) == from && moveTo(m) == to)) {
      unawaited(_play(from, to));
    } else {
      setState(() => _sel = null);
    }
  }

  Future<void> _play(int from, int to) async {
    final options = _legal.where((m) => moveFrom(m) == from && moveTo(m) == to).toList();
    if (options.isEmpty) return;
    var m = options.first;
    if (options.length > 1) {
      final promo = await showDialog<int>(
        context: context,
        builder: (c) => SimpleDialog(
          title: const Text('Wozu soll der Bauer werden?'),
          children: [
            for (final e in const [(5, 'Dame'), (4, 'Turm'), (3, 'Läufer'), (2, 'Springer')])
              SimpleDialogOption(key: Key('promo-${e.$1}'), onPressed: () => Navigator.pop(c, e.$1), child: Text(e.$2)),
          ],
        ),
      );
      if (promo == null || !mounted) return;
      m = options.firstWhere((o) => movePromo(o) == promo);
    }
    setState(() {
      _g.makeMove(m);
      _last = m;
      _sel = null;
      _hint = null;
      _legal = _g.legalMoves();
    });
    _checkEnd();
    if (!_ended) unawaited(_aiMove());
  }

  void _undo() {
    if (_thinking || _g.moveCount == 0) return;
    setState(() {
      // Meinen letzten Zug und den Antwortzug des Computers zurücknehmen.
      if (_g.side == _me && _g.moveCount >= 2) {
        _g.unmake();
        _g.unmake();
      } else if (_g.side != _me && _g.moveCount >= 1) {
        _g.unmake();
      }
      _ended = false;
      _sel = null;
      _hint = null;
      _legal = _g.legalMoves();
      _last = _g.lastMove;
    });
  }

  Future<void> _showHint() async {
    if (!_myTurn) return;
    final uci = await _ai(_g.toFen(), 2);
    if (!mounted || uci == null) return;
    final m = _g.moveFromUci(uci);
    if (m != null) setState(() => _hint = [moveFrom(m), moveTo(m)]);
  }

  static const _glyph = {1: '♟', 2: '♞', 3: '♝', 4: '♜', 5: '♛', 6: '♚'};

  Widget _piece(int p, double cell) {
    final white = (p >> 3) == 0;
    final g = '${_glyph[p & 7]}︎';
    final size = cell * 0.82;
    return SizedBox(
      width: cell,
      height: cell,
      child: Center(
        child: Stack(
          children: [
            Text(g, style: TextStyle(fontSize: size, height: 1.0, foreground: Paint()..style = PaintingStyle.stroke..strokeWidth = white ? 3 : 1.5..color = white ? Colors.black : Colors.white70)),
            Text(g, style: TextStyle(fontSize: size, height: 1.0, color: white ? Colors.white : const Color(0xFF15151F))),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // ignore: avoid_print
    print('CP build');
    final marks = <int, Color>{};
    if (_last != null) {
      marks[moveFrom(_last!)] = const Color(0x66FFEB3B);
      marks[moveTo(_last!)] = const Color(0x66FFEB3B);
    }
    if (_hint != null) {
      marks[_hint![0]] = const Color(0x8842A5F5);
      marks[_hint![1]] = const Color(0x8842A5F5);
    }
    if (_sel != null) marks[_sel!] = const Color(0x8866BB6A);
    if (!_ended && _g.inCheck) marks[_g.kingPos[_g.side]] = const Color(0x99E53935);
    final dots = <int>{if (_sel != null) for (final m in _legal) if (moveFrom(m) == _sel) moveTo(m)};
    final status = _ended
        ? 'Partie beendet.'
        : _thinking
        ? 'Computer überlegt …'
        : _g.side == _me
        ? (_g.inCheck ? 'Schach! Du bist dran.' : 'Du bist dran.')
        : '';
    return Scaffold(
      appBar: AppBar(
        title: Text('Schach · ${duelLevelName(stows.duelLevel.value)}'),
        actions: [
          IconButton(key: const Key('chess-hint'), tooltip: 'Tipp', icon: const Icon(Icons.lightbulb_outline), onPressed: _myTurn ? _showHint : null),
          IconButton(key: const Key('chess-undo'), tooltip: 'Zug zurück', icon: const Icon(Icons.undo), onPressed: (!_thinking && _g.moveCount > 0) ? _undo : null),
          PopupMenuButton<String>(
            key: const Key('chess-menu'),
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
              child: Text(status, key: const Key('chess-status'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
            ),
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: BoardView(
                    flipped: !_humanWhite,
                    marks: marks,
                    dots: dots,
                    pieceAt: (sq, cell) => _g.b[sq] == 0 ? null : _piece(_g.b[sq], cell),
                    canDrag: (sq) => _myTurn && _g.b[sq] != 0 && (_g.b[sq] >> 3) == _me && _legal.any((m) => moveFrom(m) == sq),
                    onTap: _tap,
                    onPick: _pick,
                    onMove: _drop,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Text(_last == null ? 'Weiß beginnt.' : 'Letzter Zug: ${squareName(moveFrom(_last!))}–${squareName(moveTo(_last!))}', style: const TextStyle(color: Colors.white70)),
            ),
          ],
        ),
      ),
    );
  }
}
