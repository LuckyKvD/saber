import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/figure_images.dart';
import 'package:saber/pages/games/figure_image.dart';
import 'package:saber/data/games/computer_names.dart';
import 'package:saber/data/games/game_sound.dart';
import 'package:saber/data/games/game_stats.dart';
import 'package:saber/data/games/ludo.dart';
import 'package:saber/data/games/saved_games.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/ai_hand.dart';
import 'package:saber/pages/games/tumbling_die.dart';
import 'package:saber/pages/games/duel_common.dart';
import 'package:saber/pages/games/game_rules.dart';
import 'package:saber/pages/games/win_celebration.dart';

const _seatColors = [Color(0xFFE53935), Color(0xFF1E88E5), Color(0xFFFDD835), Color(0xFF43A047)];
const _seatNames = ['Rot', 'Blau', 'Gelb', 'Grün'];

/// Einstellung eines Sitzes im Dialog: 0 aus, 1 Mensch, 2 Computer.
class NewLudo {
  NewLudo({required this.cfg, required this.names, required this.table, required this.name, this.level = 2});

  final int level;

  final List<int> cfg;
  final List<String> names;
  final bool table;
  final String name;
}

Future<NewLudo?> showNewLudoDialog(BuildContext context) {
  final cfg = [1, 2, 2, 2];
  final names = [for (var i = 0; i < 4; i++) TextEditingController(text: i == 0 ? 'Spieler 1' : ComputerNames.ludoName(i))];
  final game = TextEditingController(text: duelDefaultName('Ludo'));
  var table = false;
  var level = stows.duelLevel.value.clamp(1, 3).toInt();
  return showDialog<NewLudo>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setS) {
        final active = cfg.where((e) => e != 0).length;
        final humans = cfg.where((e) => e == 1).length;
        final ok = active >= 2 && humans >= 1;
        return AlertDialog(
          key: const Key('new-ludo-dialog'),
          title: const Text('Neues Spiel: Ludo'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < 4; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        Container(width: 18, height: 18, decoration: BoxDecoration(color: _seatColors[i], shape: BoxShape.circle, border: Border.all(color: Colors.black54))),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: SegmentedButton<int>(
                          key: Key('seat-$i'),
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(value: 0, label: Text('Aus')),
                            ButtonSegment(value: 1, label: Text('Mensch')),
                            ButtonSegment(value: 2, label: Text('PC')),
                          ],
                          selected: {cfg[i]},
                          onSelectionChanged: (s) => setS(() {
                            cfg[i] = s.first;
                            if (cfg[i] == 1 && ComputerNames.isComputerName(names[i].text)) names[i].text = 'Spieler ${i + 1}';
                            if (cfg[i] == 2 && names[i].text.startsWith('Spieler')) names[i].text = ComputerNames.ludoName(i);
                          }),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                for (var i = 0; i < 4; i++)
                  if (cfg[i] != 0) TextField(key: Key('ludo-name-$i'), controller: names[i], maxLength: 14, decoration: InputDecoration(labelText: 'Name (${_seatNames[i]})', counterText: '')),
                if (cfg.contains(2))
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text('Computer:'),
                        for (var l = 1; l <= 3; l++) ChoiceChip(key: Key('ludo-level-$l'), label: Text(duelLevelName(l)), selected: level == l, onSelected: (_) => setS(() => level = l)),
                      ],
                    ),
                  ),
                SwitchListTile(
                  key: const Key('ludo-table'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Tablet liegt zwischen den Spielern'),
                  subtitle: const Text('Namen und Würfel der oberen Spieler stehen auf dem Kopf'),
                  value: table,
                  onChanged: (v) => setS(() => table = v),
                ),
                TextField(key: const Key('ludo-game-name'), controller: game, maxLength: 30, decoration: const InputDecoration(labelText: 'Name der Partie')),
                if (!ok) const Text('Mindestens zwei Spieler, davon ein Mensch.', style: TextStyle(color: Colors.redAccent)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Abbrechen')),
            FilledButton(
              key: const Key('new-ludo-ok'),
              onPressed: ok
                  ? () => Navigator.pop(
                      c,
                      NewLudo(
                        cfg: List.of(cfg),
                        names: [for (var i = 0; i < 4; i++) names[i].text.trim().isEmpty ? _seatNames[i] : names[i].text.trim()],
                        table: table,
                        level: level,
                        name: game.text.trim().isEmpty ? duelDefaultName('Ludo') : game.text.trim(),
                      ),
                    )
                  : null,
              child: const Text('Starten'),
            ),
          ],
        );
      },
    ),
  );
}

/// Ludo für 1–4 Menschen und Computer. Die Partie wird nach jedem Zug gemerkt.
class LudoPage extends StatefulWidget {
  const LudoPage({super.key, this.seed, this.resumeLast = true, this.aiDelay = const Duration(milliseconds: 1100), this.rollTime = const Duration(milliseconds: 1200)});

  final int? seed;
  final bool resumeLast;

  /// Pause des Computers zwischen Würfeln, Figur-Wahl und Ziehen (damit man folgen kann).
  final Duration aiDelay;

  /// Dauer der Würfel-Animation.
  final Duration rollTime;

  @override
  State<LudoPage> createState() => _LudoPageState();
}

class _LudoPageState extends State<LudoPage> with WidgetsBindingObserver {
  late Ludo _g;
  final _hand = AiHandController();
  late SavedGame _sg;
  late List<bool> _human;
  var _rolling = false;
  var _face = 1;
  var _angle = 0.0;
  var _token = 0;
  var _disposed = false;
  var _endShown = false;
  final _rnd = Random();

  bool get _table => _sg.mode == 'table';
  bool get _humanTurn => _human[_g.turn];
  bool get _canRoll => !_g.over && !_rolling && _g.roll == null && _humanTurn;
  bool get _canPick => !_g.over && !_rolling && _g.roll != null && _g.options.isNotEmpty && _humanTurn;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final last = widget.resumeLast ? SavedGames.last('ludo') : null;
    if (last == null || !_load(last)) {
      _fresh(NewLudo(cfg: [1, 2, 2, 2], names: ['Spieler 1', ComputerNames.ludoName(1), ComputerNames.ludoName(2), ComputerNames.ludoName(3)], table: false, name: duelDefaultName('Ludo')));
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_advance()));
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
    _token++;
    super.dispose();
  }

  void _fresh(NewLudo o) {
    final seats = [for (var i = 0; i < 4; i++) if (o.cfg[i] != 0) i];
    _g = Ludo(seats, seed: widget.seed, names: o.names)..level = o.level;
    _human = [for (var i = 0; i < 4; i++) o.cfg[i] == 1];
    _sg = SavedGame(id: SavedGames.newId(), game: 'ludo', name: o.name, mode: o.table ? 'table' : 'normal');
    _endShown = false;
    _rolling = false;
    _token++;
    _store();
  }

  bool _load(SavedGame g) {
    final x = g.extra;
    if (x == null) return false;
    final game = x['g'];
    final h = x['h'];
    if (game is! Map || h is! List || h.length != 4) return false;
    final loaded = Ludo.fromJson(Map<String, dynamic>.from(game), seed: widget.seed);
    if (loaded == null) return false;
    _g = loaded;
    _human = [for (final e in h) e == true];
    _sg = g;
    _endShown = g.finished;
    _rolling = false;
    _token++;
    return true;
  }

  void _store() {
    _sg.extra = {'g': _g.toJson(), 'h': _human};
    if (_g.over) _sg.result = '${_g.names[_g.winner!]} gewinnt';
  }

  void _save() {
    _store();
    SavedGames.upsert(_sg);
  }

  /// Läuft, bis ein Mensch etwas tun muss oder die Partie zu Ende ist.
  Future<void> _advance() async {
    final token = ++_token;
    bool alive() => !_disposed && token == _token && mounted;
    while (alive() && !_g.over) {
      if (_g.roll == null) {
        if (_humanTurn) return; // wartet auf Tippen auf den Würfel
        await Future<void>.delayed(widget.aiDelay);
        if (!alive()) return;
        await _doRoll(token);
        if (!alive()) return;
      }
      if (_g.options.isEmpty) {
        await Future<void>.delayed(widget.aiDelay);
        if (!alive()) return;
        setState(_g.skip);
        _save();
        continue;
      }
      if (_humanTurn) return; // wartet auf die Wahl der Figur
      await Future<void>.delayed(widget.aiDelay);
      if (!alive()) return;
      final pick = _g.aiChoose(_g.options);
      final seat = _g.turn;
      final hand = GameTempo.handOn && _hand.attached;
      final cell = _hand.size.width / 11;
      Offset center((int, int) c) => Offset((c.$1 + 0.5) * cell, (c.$2 + 0.5) * cell);
      if (hand) {
        await _hand.reach(center(ludoCellOf(seat, _g.pos[seat][pick], pick)));
        if (!alive()) return;
      }
      _movePiece(pick);
      if (hand) {
        await _hand.drag(center(ludoCellOf(seat, _g.pos[seat][pick], pick)), GameTempo.ms(700));
        if (!alive()) return;
        unawaited(_hand.leave());
      }
    }
    if (alive() && _g.over) _finish();
  }

  Future<void> _doRoll(int token) async {
    setState(() => _rolling = true);
    GameSound.play('dice');
    const steps = 14;
    for (var i = 0; i < steps; i++) {
      await Future<void>.delayed(widget.rollTime ~/ steps);
      if (_disposed || token != _token) return;
      setState(() {
        _face = _rnd.nextInt(6) + 1;
        _angle = (_rnd.nextDouble() - 0.5) * 0.9;
      });
    }
    setState(() {
      _g.rollDie();
      _face = _g.roll!;
      _angle = 0;
      _rolling = false;
    });
    _save();
  }

  Future<void> _tapDie() async {
    if (!_canRoll) return;
    final token = ++_token;
    await _doRoll(token);
    if (_disposed || token != _token) return;
    unawaited(_advance());
  }

  void _movePiece(int i) {
    if (!_g.options.contains(i)) return;
    setState(() => _g.move(i));
    GameSound.play('piece', volume: _g.note.contains('schlägt') ? 0.9 : 0.55);
    _save();
  }

  void _tapPiece(int seat, int i) {
    if (!_canPick || seat != _g.turn) return;
    _movePiece(i);
    unawaited(_advance());
  }

  void _finish() {
    if (_endShown || !_g.over) return;
    _endShown = true;
    _save();
    final w = _g.winner!;
    final humans = [for (final s in _g.seats) if (_human[s]) _g.names[s]];
    final hasPc = _g.seats.any((s) => !_human[s]);
    final stats = GameStats.parse(stows.gameStats.value)..ludoDone(humans: humans, winner: _human[w] ? _g.names[w] : null, level: hasPc ? _g.level : null);
    stows.gameStats.value = stats.toJson();
    final rec = stats.duels['ludoP:${_g.names[w]}'];
    final lv = hasPc ? ' (Computer: ${duelLevelName(_g.level)})' : '';
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      bool? again;
      if (_human[w]) {
        again = await showWinCelebration(
          context,
          title: '${_g.names[w]} gewinnt!',
          badge: rec != null && rec.streak >= 2 ? '${rec.streak} Siege in Folge!' : null,
          lines: ['Alle vier Figuren sind im Ziel$lv.', if (rec != null) '${_g.names[w]}: ${rec.won} Siege aus ${rec.played} Partien'],
          againKey: const Key('ludo-again'),
        );
      } else {
        again = await showHumanEnd(context, title: '${_g.names[w]} gewinnt', reason: 'Alle vier Figuren von ${_g.names[w]} sind im Ziel$lv.', againKey: const Key('ludo-again'));
      }
      if (again == true && mounted) await _newGame();
    });
  }

  Future<void> _newGame() async {
    final o = await showNewLudoDialog(context);
    if (o == null || !mounted) return;
    if (!_g.over) _save();
    setState(() => _fresh(o));
    unawaited(_advance());
  }

  Future<void> _openSaved() async {
    final g = await showSavedGamesDialog(context, 'ludo', currentId: _sg.id);
    if (g == null || !mounted) return;
    _save();
    if (_load(g)) {
      setState(() {});
      unawaited(_advance());
    }
  }

  @override
  Widget build(BuildContext context) {
    final turnSeat = _g.turn;
    final status = _g.over ? _g.note : (_canRoll ? '${_g.names[turnSeat]}: Tippe auf den Würfel.' : (_canPick ? '${_g.names[turnSeat]}: Tippe eine leuchtende Figur an.' : _g.note));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ludo'),
        actions: [
          IconButton(
            key: const Key('ludo-roll'),
            tooltip: 'Würfeln',
            icon: const Icon(Icons.casino_outlined),
            onPressed: _canRoll ? _tapDie : null,
          ),
          PopupMenuButton<String>(
            key: const Key('ludo-menu'),
            onSelected: (v) async {
              if (v == 'new') await _newGame();
              if (v == 'saved') await _openSaved();
              if (v == 'rules') await showGameRules(context, 'ludo', 'Ludo');
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'new', child: Text('Neues Spiel …')),
              PopupMenuItem(value: 'saved', child: Text('Gemerkte Partien …')),
              PopupMenuItem(value: 'rules', child: Text('Regeln')),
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
              child: Text(status, key: const Key('ludo-status'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
            ),
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final side = min(box.maxWidth, box.maxHeight);
                      return SizedBox(width: side, height: side, child: _board(side / 11));
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _board(double cell) {
    final children = <Widget>[
      Positioned.fill(child: CustomPaint(painter: _BoardPainter(_g.seats))),
      if (BoardSkin.usable('brett_ludo')) ...[
        // Bild: 48 von 2048 px Rand, die 11 x 11 Felder füllen den Rest.
        Positioned(left: -48 * 11 * cell / 1952, top: -48 * 11 * cell / 1952, width: 2048 * 11 * cell / 1952, height: 2048 * 11 * cell / 1952, child: const BoardSkin(name: 'brett_ludo')),
        Positioned.fill(child: CustomPaint(key: const Key('ludo-skin-shade'), painter: _SkinShade(_g.seats))),
      ],
    ];
    // Würfel- und Namensblöcke der Sitze.
    const dieAt = [(2, 2), (7, 2), (7, 7), (2, 7)];
    const nameAt = [(2, 0), (7, 0), (7, 9), (2, 9)];
    for (final s in _g.seats) {
      final turned = _table && (s == 0 || s == 1);
      final mine = s == _g.turn && !_g.over;
      final value = mine ? _face : (_g.lastMove != null && _g.lastMove![0] == s ? 0 : 0);
      final d = dieAt[s];
      children.add(
        Positioned(
          left: d.$1 * cell,
          top: d.$2 * cell,
          width: cell * 2,
          height: cell * 2,
          child: RotatedBox(
            quarterTurns: turned ? 2 : 0,
            child: GestureDetector(
              key: Key('ludo-die-$s'),
              behavior: HitTestBehavior.opaque,
              onTap: mine ? _tapDie : null,
              child: Center(
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 200),
                  opacity: mine ? 1 : 0.28,
                  child: TumblingDie(rolling: mine && _rolling, size: cell * 1.5, child: Transform.rotate(angle: mine ? _angle : 0, child: _DieFace(value: mine ? value : 6, size: cell * 1.5, color: _seatColors[s], ring: mine && _canRoll))),
                ),
              ),
            ),
          ),
        ),
      );
      final n = nameAt[s];
      children.add(
        Positioned(
          left: n.$1 * cell,
          top: n.$2 * cell,
          width: cell * 2,
          height: cell * 2,
          child: RotatedBox(
            quarterTurns: turned ? 2 : 0,
            child: Center(
              child: Text(
                _g.names[s],
                key: Key('ludo-name-label-$s'),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.black,
                  fontWeight: mine ? FontWeight.w900 : FontWeight.w600,
                  fontSize: max(11, cell * 0.36),
                  // heller Saum, damit die Schrift auf jedem Bild lesbar bleibt
                  shadows: const [Shadow(color: Colors.white, blurRadius: 4), Shadow(color: Colors.white, offset: Offset(1, 1)), Shadow(color: Colors.white, offset: Offset(-1, -1))],
                ),
              ),
            ),
          ),
        ),
      );
    }
    // Figuren
    for (final s in _g.seats) {
      for (var i = 0; i < 4; i++) {
        final c = ludoCellOf(s, _g.pos[s][i], i);
        final movable = _canPick && s == _g.turn && _g.options.contains(i);
        children.add(
          AnimatedPositioned(
            key: Key('ludo-piece-$s-$i'),
            duration: GameTempo.ms(700),
            curve: Curves.easeInOut,
            left: c.$1 * cell + cell * 0.08,
            top: c.$2 * cell + cell * 0.08,
            width: cell * 0.84,
            height: cell * 0.84,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: movable ? () => _tapPiece(s, i) : null,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  if (movable && stows.figureStyle.value == 1)
                    const Positioned.fill(
                      child: DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, color: Color(0x55FFFFFF), boxShadow: [BoxShadow(color: Colors.white70, blurRadius: 10, spreadRadius: 3)])),
                    ),
                  FigureImage(name: FigureImages.ludoName(s, i), size: cell * 0.84, scale: 1.7, fallback: _Pawn(color: _seatColors[s], glow: movable)),
                ],
              ),
            ),
          ),
        );
      }
    }
    children.add(Positioned.fill(child: AiHandOverlay(controller: _hand)));
    return Stack(clipBehavior: Clip.none, children: children);
  }
}

class _Pawn extends StatelessWidget {
  const _Pawn({required this.color, required this.glow});

  final Color color;
  final bool glow;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [Color.lerp(color, Colors.white, 0.45)!, color, Color.lerp(color, Colors.black, 0.35)!], stops: const [0, 0.55, 1], center: const Alignment(-0.35, -0.35)),
        border: Border.all(color: glow ? Colors.white : Colors.black87, width: glow ? 3 : 1.5),
        boxShadow: [BoxShadow(color: glow ? Colors.white70 : Colors.black45, blurRadius: glow ? 9 : 3, spreadRadius: glow ? 2 : 0, offset: glow ? Offset.zero : const Offset(1, 2))],
      ),
    );
  }
}

class _DieFace extends StatelessWidget {
  const _DieFace({required this.value, required this.size, required this.color, required this.ring});

  final int value;
  final double size;
  final Color color;
  final bool ring;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('ludo-die-face'),
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: const Color(0xFFFFFDF5),
        borderRadius: BorderRadius.circular(size * 0.18),
        border: Border.all(color: ring ? Colors.amber : color, width: ring ? 4 : 3),
        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 5, offset: Offset(2, 3))],
      ),
      child: CustomPaint(painter: _PipPainter(value)),
    );
  }
}

class _PipPainter extends CustomPainter {
  _PipPainter(this.value);

  final int value;

  static const _layout = <int, List<(int, int)>>{
    1: [(1, 1)],
    2: [(0, 0), (2, 2)],
    3: [(0, 0), (1, 1), (2, 2)],
    4: [(0, 0), (2, 0), (0, 2), (2, 2)],
    5: [(0, 0), (2, 0), (1, 1), (0, 2), (2, 2)],
    6: [(0, 0), (2, 0), (0, 1), (2, 1), (0, 2), (2, 2)],
  };

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xFF222222);
    final w = size.width;
    for (final p in _layout[value.clamp(1, 6)]!) {
      canvas.drawCircle(Offset(w * (0.24 + 0.26 * p.$1), w * (0.24 + 0.26 * p.$2)), w * 0.075, paint);
    }
  }

  @override
  bool shouldRepaint(_PipPainter old) => old.value != value;
}

/// Auf dem Bildbrett: Plätze nicht mitspielender Farben abdunkeln.
class _SkinShade extends CustomPainter {
  _SkinShade(this.active);

  final List<int> active;

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / 11;
    Offset ctr((int, int) c) => Offset((c.$1 + 0.5) * cell, (c.$2 + 0.5) * cell);
    final paint = Paint()..color = const Color(0xAA757575);
    for (var s = 0; s < 4; s++) {
      if (active.contains(s)) continue;
      for (final c in [...ludoHouse[s], ...ludoLane[s], ludoLoop[s * 10]]) {
        canvas.drawCircle(ctr(c), cell * 0.42, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_SkinShade old) => old.active.length != active.length;
}

class _BoardPainter extends CustomPainter {
  _BoardPainter(this.active);

  final List<int> active;

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / 11;
    Offset ctr((int, int) c) => Offset((c.$1 + 0.5) * cell, (c.$2 + 0.5) * cell);
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(cell * 0.4)), Paint()..color = const Color(0xFFD9BE8A));
    for (var s = 0; s < 4; s++) {
      final on = active.contains(s);
      final base = _seatColors[s];
      final tint = on ? base : Colors.grey;
      final hx = ludoHouse[s].map((e) => e.$1).reduce(min).toDouble();
      final hy = ludoHouse[s].map((e) => e.$2).reduce(min).toDouble();
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(hx * cell + cell * 0.05, hy * cell + cell * 0.05, cell * 1.9, cell * 1.9), Radius.circular(cell * 0.3)),
        Paint()..color = tint.withValues(alpha: on ? 0.55 : 0.25),
      );
      for (final c in ludoHouse[s]) {
        canvas.drawCircle(ctr(c), cell * 0.38, Paint()..color = Colors.black.withValues(alpha: 0.25));
      }
      for (final c in ludoLane[s]) {
        canvas.drawCircle(ctr(c), cell * 0.4, Paint()..color = tint.withValues(alpha: on ? 0.85 : 0.35));
        canvas.drawCircle(ctr(c), cell * 0.4, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.5..color = Colors.black54);
      }
    }
    for (var i = 0; i < 40; i++) {
      final isStart = i % 10 == 0;
      final seat = i ~/ 10;
      final fill = isStart ? (active.contains(seat) ? _seatColors[seat] : Colors.grey) : const Color(0xFFFFF6DF);
      canvas.drawCircle(ctr(ludoLoop[i]), cell * 0.4, Paint()..color = fill);
      canvas.drawCircle(ctr(ludoLoop[i]), cell * 0.4, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.5..color = Colors.black54);
    }
    // Mitte
    canvas.drawCircle(ctr((5, 5)), cell * 0.42, Paint()..color = const Color(0xFFFFD54F));
    canvas.drawCircle(ctr((5, 5)), cell * 0.42, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = Colors.black54);
  }

  @override
  bool shouldRepaint(_BoardPainter old) => old.active.length != active.length;
}
