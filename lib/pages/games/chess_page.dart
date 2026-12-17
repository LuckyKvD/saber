import 'dart:async';
import 'package:saber/components/scroll_actions.dart';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/figure_images.dart';
import 'package:saber/pages/games/figure_image.dart';
import 'package:saber/data/games/chess.dart';
import 'package:saber/data/games/game_sound.dart';
import 'package:saber/data/games/saved_games.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/ai_hand.dart';
import 'package:saber/pages/games/board_view.dart';
import 'package:saber/pages/games/duel_common.dart';
import 'package:saber/pages/games/game_rules.dart';
import 'package:saber/pages/games/move_list.dart';
import 'package:saber/pages/games/win_celebration.dart';

/// Schach: gegen den Computer oder zu zweit. Figuren ziehen oder Feld antippen, dann Ziel antippen.
/// Die Partie wird nach jedem Zug gemerkt und beim nächsten Öffnen fortgesetzt.
class ChessPage extends StatefulWidget {
  const ChessPage({super.key, this.ai, this.fen, this.resumeLast = true});

  /// Computergegner (Tests setzen einen eigenen); Standard rechnet in einem eigenen Isolate.
  final Future<String?> Function(String fen, int level)? ai;

  /// Startstellung (Tests); solche Partien werden nicht gemerkt.
  final String? fen;

  /// Zuletzt offene Partie wieder aufnehmen.
  final bool resumeLast;

  @override
  State<ChessPage> createState() => _ChessPageState();
}

class _ChessPageState extends State<ChessPage> with WidgetsBindingObserver {
  late Chess _g;
  late SavedGame _sg;
  final List<String> _labels = [];
  final List<String> _ucis = [];
  int? _sel;
  List<int> _legal = [];
  int? _last;
  List<int>? _hint;
  int? _hideSq;
  final _hand = AiHandController();
  var _thinking = false;
  var _ended = false;
  var _disposed = false;

  Future<String?> _ai(String fen, int level) => (widget.ai ?? chessBestMoveAsync)(fen, level);

  bool get _human => _sg.mode != 'ai';
  int get _me => _sg.humanWhite ? 0 : 1;
  bool _mine(int side) => _human || side == _me;
  bool get _myTurn => !_ended && !_thinking && _mine(_g.side);
  bool get _persist => widget.fen == null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final last = widget.resumeLast && _persist ? SavedGames.last('schach') : null;
    if (last != null) {
      _load(last);
    } else {
      _sg = SavedGame(id: SavedGames.newId(), game: 'schach', name: duelDefaultName('Schach'), level: stows.duelLevel.value);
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
    if (!_persist || _ucis.isEmpty && !_sg.finished) return;
    _sg.moves = List.of(_ucis);
    SavedGames.upsert(_sg);
  }

  void _start() {
    _g = widget.fen == null ? Chess.start() : Chess.fromFen(widget.fen!);
    _g.trackHistory = true;
    _labels.clear();
    _ucis.clear();
    _sel = null;
    _last = null;
    _hint = null;
    _ended = false;
    _thinking = false;
    _legal = _g.legalMoves();
    if (!_mine(_g.side)) WidgetsBinding.instance.addPostFrameCallback((_) => _aiMove());
  }

  void _load(SavedGame g) {
    _sg = g;
    _start();
    for (final u in g.moves) {
      final m = _g.moveFromUci(u);
      if (m == null) break;
      _apply(m, sound: false);
    }
    _legal = _g.legalMoves();
    if (g.finished) {
      _ended = true;
    } else if (!_mine(_g.side)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _aiMove());
    }
  }

  /// Zug ausführen, in die Zugfolge eintragen und das Geräusch spielen.
  void _apply(int m, {bool sound = true}) {
    var label = chessMoveLabel(_g, m);
    final capture = _g.b[moveTo(m)] != 0;
    _ucis.add(moveToUci(m));
    _g.makeMove(m);
    if (_g.inCheck) label += _g.legalMoves().isEmpty ? '#' : '+';
    _labels.add(label);
    _last = m;
    if (sound) GameSound.play('piece', volume: capture ? 0.8 : 0.55);
  }

  Future<void> _aiMove() async {
    if (_disposed || _ended || _mine(_g.side) || _thinking) return;
    setState(() => _thinking = true);
    final uci = await _ai(_g.toFen(), _sg.level);
    if (_disposed) return;
    final m = uci == null ? null : _g.moveFromUci(uci);
    final hand = m != null && GameTempo.handOn && _hand.attached;
    if (hand) {
      final flipped = _flippedNow;
      final cell = _hand.size.width / 8;
      Offset c(int sq) => Offset(((flipped ? 7 - (sq & 7) : (sq & 7)) + 0.5) * cell, ((flipped ? (sq >> 3) : 7 - (sq >> 3)) + 0.5) * cell);
      await _hand.reach(c(moveFrom(m)));
      if (_disposed) return;
      final ghost = SizedBox(width: cell, height: cell, child: _piece(_g.b[moveFrom(m)], cell));
      setState(() => _hideSq = moveFrom(m));
      await _hand.drag(c(moveTo(m)), GameTempo.ms(750), ghost: ghost, ghostSize: cell);
      if (_disposed) return;
    }
    setState(() {
      _thinking = false;
      _hideSq = null;
      if (m != null) {
        _apply(m);
        _legal = _g.legalMoves();
      }
    });
    if (hand) unawaited(_hand.leave());
    _save();
    _checkEnd();
  }

  bool get _flippedNow => _sg.mode == 'pass' ? _g.side == 1 : (_sg.mode == 'ai' ? !_sg.humanWhite : false);

  String _name(int side) => side == 0 ? _sg.p1 : _sg.p2;

  void _checkEnd() {
    if (_ended || _disposed) return;
    final r = _g.result();
    if (r == ChessResult.ongoing) return;
    late final int? winner; // Seite oder null = Remis
    late final String reason;
    switch (r) {
      case ChessResult.checkmate:
        winner = 1 - _g.side;
        reason = 'Schachmatt.';
      case ChessResult.stalemate:
        winner = null;
        reason = 'Patt: Der Spieler am Zug kann nicht ziehen, steht aber nicht im Schach.';
      case ChessResult.drawFifty:
        winner = null;
        reason = 'Remis nach der 50-Züge-Regel.';
      case ChessResult.drawMaterial:
        winner = null;
        reason = 'Remis: zu wenig Material zum Mattsetzen.';
      case ChessResult.drawRepetition:
        winner = null;
        reason = 'Remis durch dreifache Stellungswiederholung.';
      case ChessResult.ongoing:
        return;
    }
    _finish(winner, reason);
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
        again = await showHumanEnd(
          context,
          title: winner == null ? 'Remis' : '${_name(winner)} gewinnt!',
          reason: reason,
          againKey: const Key('chess-again'),
          celebrate: winner != null,
        );
      } else {
        final o = winner == null ? DuelOutcome.draw : (winner == _me ? DuelOutcome.win : DuelOutcome.loss);
        final text = winner == null
            ? reason
            : (o == DuelOutcome.win ? '$reason Du hast gewonnen.' : '$reason Der Computer hat gewonnen.');
        again = await showDuelEnd(context, game: 'Schach', keyPrefix: 'schach', outcome: o, reason: text, againKey: const Key('chess-again'), level: _sg.level);
      }
      if (again == true && mounted) await _newGame();
    });
  }

  void _pick(int sq) {
    if (!_myTurn) return;
    final p = _g.b[sq];
    if (p != 0 && (p >> 3) == _g.side && _legal.any((m) => moveFrom(m) == sq)) {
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
      _sel = (p != 0 && (p >> 3) == _g.side && _legal.any((m) => moveFrom(m) == sq) && sq != s) ? sq : null;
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
      final promo = await showDialog<int>(useRootNavigator: false, 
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
      _apply(m);
      _sel = null;
      _hint = null;
      _legal = _g.legalMoves();
    });
    _save();
    _checkEnd();
    if (!_ended) unawaited(_aiMove());
  }

  void _undo() {
    if (_thinking || _g.moveCount == 0) return;
    setState(() {
      // Gegen den Computer: meinen letzten Zug und seine Antwort zurücknehmen; zu zweit nur den letzten Zug.
      final steps = (!_human && _g.side == _me && _g.moveCount >= 2) ? 2 : 1;
      for (var i = 0; i < steps && _g.moveCount > 0; i++) {
        _g.unmake();
        _labels.removeLast();
        _ucis.removeLast();
      }
      _ended = false;
      _sg.result = null;
      _sel = null;
      _hint = null;
      _legal = _g.legalMoves();
      _last = _g.lastMove;
    });
    _save();
    if (!_ended && !_mine(_g.side)) unawaited(_aiMove());
  }

  Future<void> _showHint() async {
    if (!_myTurn) return;
    final uci = await _ai(_g.toFen(), 2);
    if (!mounted || uci == null) return;
    final m = _g.moveFromUci(uci);
    if (m != null) setState(() => _hint = [moveFrom(m), moveTo(m)]);
  }

  Future<void> _newGame() async {
    final o = await showNewDuelDialog(context, title: 'Schach', whiteLabel: 'Weiß', blackLabel: 'Schwarz');
    if (o == null || !mounted) return;
    if (!_ended) _save();
    stows.duelLevel.value = o.level;
    setState(() {
      _sg = SavedGame(id: SavedGames.newId(), game: 'schach', name: o.name, mode: o.mode, level: o.level, humanWhite: o.humanWhite, p1: o.mode == 'ai' ? 'Du' : o.p1, p2: o.mode == 'ai' ? 'Computer' : o.p2);
      _start();
    });
  }

  Future<void> _openSaved() async {
    final g = await showSavedGamesDialog(context, 'schach', currentId: _sg.id);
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
          FilledButton(key: const Key('chess-draw-ok'), onPressed: () => Navigator.pop(c, true), child: const Text('Ja, Remis')),
        ],
      ),
    );
    if (ok == true) _finish(null, 'Remis vereinbart.');
  }

  Widget _piece(int p, double cell) {
    final turned = _sg.mode == 'table' && (p >> 3) == 1;
    final drawn = SizedBox(width: cell, height: cell, child: CustomPaint(painter: _PiecePainter(p & 7, (p >> 3) == 0)));
    final w = FigureImage(name: FigureImages.chessName((p >> 3) == 0, p & 7), size: cell, scale: 1.2, fallback: drawn);
    return turned ? RotatedBox(quarterTurns: 2, child: w) : w;
  }

  String _statusFor(int side) {
    if (_ended) return 'Partie beendet.';
    if (_g.side != side) return '';
    if (_thinking) return 'Computer überlegt …';
    final who = _human ? '${_name(side)}, du' : 'Du';
    return _g.inCheck ? 'Schach! $who bist dran.' : '$who bist dran.';
  }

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
    final flipped = _flippedNow;
    final aiStatus = _statusFor(_human ? _g.side : _me);
    const statusStyle = TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16);
    final modeText = _human ? '2 Spieler' : duelLevelName(_sg.level);
    return Scaffold(
      appBar: AppBar(
        title: Text('Schach · $modeText'),
        actions: [ScrollActions(children: [
          IconButton(key: const Key('chess-hint'), tooltip: 'Tipp', icon: const Icon(Icons.lightbulb_outline), onPressed: _myTurn ? _showHint : null),
          IconButton(key: const Key('chess-undo'), tooltip: 'Zug zurück', icon: const Icon(Icons.undo), onPressed: (!_thinking && _g.moveCount > 0) ? _undo : null),
          PopupMenuButton<String>(
            key: const Key('chess-menu'),
            onSelected: (v) async {
              if (v == 'new') await _newGame();
              if (v == 'saved') await _openSaved();
              if (v == 'rules') await showGameRules(context, 'schach', 'Schach');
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
                child: RotatedBox(quarterTurns: 2, child: Text(_statusFor(1), key: const Key('chess-status-top'), style: statusStyle)),
              ),
            if (_sg.mode != 'table')
              Padding(
                padding: const EdgeInsets.all(10),
                child: Text(aiStatus, key: const Key('chess-status'), style: statusStyle),
              ),
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: BoardFrame(
                    skinName: 'brett_schach',
                    child: Stack(children: [
                    BoardView(
                    skin: BoardSkin.usable('brett_schach'),
                    flipped: flipped,
                    marks: marks,
                    dots: dots,
                    pieceAt: (sq, cell) => (_g.b[sq] == 0 || sq == _hideSq) ? null : _piece(_g.b[sq], cell),
                    canDrag: (sq) => _myTurn && _g.b[sq] != 0 && (_g.b[sq] >> 3) == _g.side && _legal.any((m) => moveFrom(m) == sq),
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
                child: Text(_statusFor(0), key: const Key('chess-status'), style: statusStyle),
              ),
            MoveList(moves: _labels, whiteName: _sg.p1, blackName: _sg.p2),
            Padding(
              padding: const EdgeInsets.all(8),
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
