import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/games/chess.dart';
import 'package:saber/data/games/game_sound.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/board_view.dart';
import 'package:saber/pages/games/duel_common.dart';
import 'package:saber/pages/games/move_list.dart';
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
  final List<String> _labels = [];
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
    _new();

  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _new() {
    _g = widget.fen == null ? Chess.start() : Chess.fromFen(widget.fen!);
    _g.trackHistory = true;
    _labels.clear();
    _sel = null;
    _legal = _g.legalMoves();
    _last = null;
    _hint = null;
    _ended = false;
    _thinking = false;
    if (_g.side != _me) WidgetsBinding.instance.addPostFrameCallback((_) => _aiMove());
  }

  /// Zug ausführen, in die Zugfolge eintragen und das Geräusch spielen.
  void _record(int m) {
    var label = chessMoveLabel(_g, m);
    final capture = _g.b[moveTo(m)] != 0;
    _g.makeMove(m);
    if (_g.inCheck) label += _g.legalMoves().isEmpty ? '#' : '+';
    _labels.add(label);
    _last = m;
    GameSound.play('piece', volume: capture ? 0.8 : 0.55);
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
        _record(m);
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
      _record(m);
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
        _labels.removeRange(_labels.length - 2, _labels.length);
      } else if (_g.side != _me && _g.moveCount >= 1) {
        _g.unmake();
        _labels.removeLast();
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

  Widget _piece(int p, double cell) => SizedBox(width: cell, height: cell, child: CustomPaint(painter: _PiecePainter(p & 7, (p >> 3) == 0)));

  @override
  Widget build(BuildContext context) {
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
            MoveList(moves: _labels),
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

/// Gezeichnete Figur (keine Schriftzeichen, damit sie auf jedem Gerät gleich aussieht).
class _PiecePainter extends CustomPainter {
  _PiecePainter(this.type, this.white);

  final int type;
  final bool white;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    Offset o(double x, double y) => Offset(x * w, y * w);
    Path poly(List<List<double>> pts) {
      final path = Path()..moveTo(pts.first[0] * w, pts.first[1] * w);
      for (final q in pts.skip(1)) {
        path.lineTo(q[0] * w, q[1] * w);
      }
      return path..close();
    }

    final path = Path()..addRRect(RRect.fromRectAndRadius(Rect.fromLTRB(0.2 * w, 0.82 * w, 0.8 * w, 0.9 * w), Radius.circular(0.03 * w)));
    switch (type) {
      case 1:
        path
          ..addOval(Rect.fromCircle(center: o(0.5, 0.3), radius: 0.13 * w))
          ..addPath(poly([[0.4, 0.42], [0.6, 0.42], [0.68, 0.8], [0.32, 0.8]]), Offset.zero);
      case 2:
        path.addPath(poly([[0.28, 0.8], [0.36, 0.52], [0.3, 0.44], [0.48, 0.16], [0.56, 0.24], [0.7, 0.4], [0.72, 0.8]]), Offset.zero);
      case 3:
        path
          ..addOval(Rect.fromCircle(center: o(0.5, 0.18), radius: 0.06 * w))
          ..addOval(Rect.fromCenter(center: o(0.5, 0.42), width: 0.3 * w, height: 0.42 * w))
          ..addPath(poly([[0.38, 0.6], [0.62, 0.6], [0.7, 0.8], [0.3, 0.8]]), Offset.zero);
      case 4:
        path
          ..addPath(poly([[0.3, 0.35], [0.7, 0.35], [0.72, 0.8], [0.28, 0.8]]), Offset.zero)
          ..addRect(Rect.fromLTRB(0.26 * w, 0.2 * w, 0.38 * w, 0.35 * w))
          ..addRect(Rect.fromLTRB(0.44 * w, 0.2 * w, 0.56 * w, 0.35 * w))
          ..addRect(Rect.fromLTRB(0.62 * w, 0.2 * w, 0.74 * w, 0.35 * w));
      case 5:
        path.addPath(poly([[0.25, 0.3], [0.35, 0.52], [0.42, 0.26], [0.5, 0.52], [0.58, 0.26], [0.65, 0.52], [0.75, 0.3], [0.7, 0.8], [0.3, 0.8]]), Offset.zero);
        for (final c in const [[0.25, 0.27], [0.42, 0.22], [0.58, 0.22], [0.75, 0.27]]) {
          path.addOval(Rect.fromCircle(center: o(c[0], c[1]), radius: 0.045 * w));
        }
      case 6:
        path
          ..addPath(poly([[0.32, 0.4], [0.68, 0.4], [0.72, 0.8], [0.28, 0.8]]), Offset.zero)
          ..addRect(Rect.fromLTRB(0.46 * w, 0.1 * w, 0.54 * w, 0.4 * w))
          ..addRect(Rect.fromLTRB(0.39 * w, 0.18 * w, 0.61 * w, 0.26 * w));
    }
    canvas.drawPath(path, Paint()..color = white ? const Color(0xFFF8F4E8) : const Color(0xFF22222E));
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = max(1.5, w * 0.03)
        ..color = white ? const Color(0xFF3A2E1E) : const Color(0xFFD8D0BC),
    );
    if (type == 2) {
      canvas.drawCircle(o(0.5, 0.3), 0.025 * w, Paint()..color = white ? const Color(0xFF3A2E1E) : const Color(0xFFD8D0BC));
    }
  }

  @override
  bool shouldRepaint(_PiecePainter old) => old.type != type || old.white != white;
}
