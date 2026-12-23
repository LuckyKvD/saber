import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/components/second_screen/screen_mirror.dart';
import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/games/computer_names.dart';
import 'package:saber/data/games/game_sound.dart';
import 'package:saber/data/games/game_stats.dart';
import 'package:saber/data/games/saved_games.dart';
import 'package:saber/data/games/schebulon.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/die3d.dart';
import 'package:saber/pages/games/duel_common.dart';
import 'package:saber/pages/games/game_rules.dart';
import 'package:saber/pages/games/win_celebration.dart';

const _dieColors = [Color(0xFFD32F2F), Color(0xFF1565C0), Color(0xFFF9A825), Color(0xFF2E7D32), Color(0xFF7B1FA2)];
const _seatColors = [Color(0xFFE53935), Color(0xFF1E88E5), Color(0xFFFDD835), Color(0xFF43A047)];

/// Einstellung für ein neues Spiel: je Platz 0 aus, 1 Mensch, 2 Computer.
class NewSchebulon {
  NewSchebulon({required this.cfg, required this.names, required this.name, this.level = 2});

  final List<int> cfg;
  final List<String> names;
  final String name;
  final int level;
}

Future<NewSchebulon?> showNewSchebulonDialog(BuildContext context) {
  final cfg = [1, 2, 0, 0];
  final taken = <String>{};
  String fresh() {
    final n = ComputerNames.schebulonName(taken);
    taken.add(n);
    return n;
  }

  final names = [TextEditingController(text: 'Spieler 1'), TextEditingController(text: fresh()), TextEditingController(text: 'Spieler 3'), TextEditingController(text: 'Spieler 4')];
  final game = TextEditingController(text: duelDefaultName('Schebulon'));
  var level = stows.duelLevel.value.clamp(1, 3).toInt();
  return showDialog<NewSchebulon>(useRootNavigator: false, 
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setS) {
        final active = cfg.where((e) => e != 0).length;
        final humans = cfg.where((e) => e == 1).length;
        final ok = active >= 1 && humans >= 1;
        return AlertDialog(
          key: const Key('new-schebulon-dialog'),
          title: const Text('Neues Spiel: Schebulon'),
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
                              key: Key('sb-seat-$i'),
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
                                if (cfg[i] == 2 && names[i].text.startsWith('Spieler')) names[i].text = fresh();
                              }),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                for (var i = 0; i < 4; i++)
                  if (cfg[i] != 0) TextField(contextMenuBuilder: federContextMenu, key: Key('sb-name-$i'), controller: names[i], maxLength: 14, decoration: InputDecoration(labelText: 'Name (Platz ${i + 1})', counterText: '')),
                if (cfg.contains(2))
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text('Computer:'),
                        for (var l = 1; l <= 3; l++) ChoiceChip(key: Key('sb-level-$l'), label: Text(duelLevelName(l)), selected: level == l, onSelected: (_) => setS(() => level = l)),
                      ],
                    ),
                  ),
                TextField(contextMenuBuilder: federContextMenu, key: const Key('sb-game-name'), controller: game, maxLength: 30, decoration: const InputDecoration(labelText: 'Name der Partie')),
                if (!ok) const Text('Mindestens ein Mensch.', style: TextStyle(color: Colors.redAccent)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Abbrechen')),
            FilledButton(
              key: const Key('new-schebulon-ok'),
              onPressed: ok
                  ? () => Navigator.pop(
                      c,
                      NewSchebulon(
                        cfg: List.of(cfg),
                        names: [for (var i = 0; i < 4; i++) names[i].text.trim().isEmpty ? 'Platz ${i + 1}' : names[i].text.trim()],
                        level: level,
                        name: game.text.trim().isEmpty ? duelDefaultName('Schebulon') : game.text.trim(),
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

/// Schebulon für 1–4 Spieler (Menschen und Computer). Die Partie wird nach jeder Änderung gemerkt.
class SchebulonPage extends StatefulWidget {
  const SchebulonPage({super.key, this.seed, this.resumeLast = true, this.aiDelay = const Duration(milliseconds: 1000), this.rollTime = const Duration(milliseconds: 1100)});

  final int? seed;
  final bool resumeLast;

  /// Pause des Computers zwischen seinen Schritten.
  final Duration aiDelay;

  /// Dauer der Würfelanimation.
  final Duration rollTime;

  @override
  State<SchebulonPage> createState() => _SchebulonPageState();
}

class _SchebulonPageState extends State<SchebulonPage> with WidgetsBindingObserver {
  final _mirror = ScreenMirror();

  late Schebulon _g;
  late SavedGame _sg;
  late List<bool> _human;
  var _rolling = false;
  var _token = 0;
  var _disposed = false;
  var _endShown = false;
  int? _sel;
  var _throwNo = 0;

  /// Während ein Finger auf dem Tisch liegt, blättert die Seite nicht: Wischen soll würfeln.
  var _lockScroll = false;
  final _last = List.generate(4, (_) => [1, 2, 3, 4, 5]);

  bool get _humanTurn => _human[_g.turn];
  bool get _canRoll => !_g.over && !_rolling && _humanTurn && _g.canRoll;
  /// Reihenfolge in der Ablage: Platz `s` gehört dem Würfel `_order[s]`. Der Spieler darf sie frei umlegen,
  /// auch während die anderen Würfel rollen (für Straßen und Ähnliches).
  final List<int> _order = [0, 1, 2, 3, 4];

  bool get _canArrange => !_g.over && _humanTurn && _g.rolled;

  void _dropOnSlot(int die, int slot) {
    final from = _order.indexOf(die);
    setState(() {
      if (from != slot) {
        final other = _order[slot];
        _order[slot] = die;
        _order[from] = other;
      }
      if (!_g.held[die] && _canHold) _g.toggleHold(die);
    });
    _save();
  }

  bool get _canHold => !_g.over && !_rolling && _humanTurn && _g.canHold;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final last = widget.resumeLast ? SavedGames.last('schebulon') : null;
    if (last == null || !_load(last)) {
      _fresh(NewSchebulon(cfg: [1, 2, 0, 0], names: ['Spieler 1', ComputerNames.schebulonName({}), 'Spieler 3', 'Spieler 4'], name: duelDefaultName('Schebulon')));
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_advance()));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _save();
  }

  @override
  void dispose() {
    _mirror.dispose();
    _save();
    WidgetsBinding.instance.removeObserver(this);
    _disposed = true;
    _token++;
    super.dispose();
  }

  void _fresh(NewSchebulon o) {
    final seats = [for (var i = 0; i < 4; i++) if (o.cfg[i] != 0) i];
    _g = Schebulon([for (final s in seats) o.names[s]], seed: widget.seed, level: o.level);
    _human = [for (final s in seats) o.cfg[s] == 1];
    _sg = SavedGame(id: SavedGames.newId(), game: 'schebulon', name: o.name, mode: 'normal', level: o.level);
    _endShown = false;
    _rolling = false;
    _sel = null;
    _token++;
    _store();
  }

  bool _load(SavedGame g) {
    final x = g.extra;
    if (x == null) return false;
    final game = x['g'];
    final h = x['h'];
    if (game is! Map || h is! List) return false;
    final loaded = Schebulon.fromJson(Map<String, dynamic>.from(game), seed: widget.seed);
    if (loaded == null || h.length != loaded.players) return false;
    _g = loaded;
    _human = [for (final e in h) e == true];
    _sg = g;
    _endShown = g.finished;
    _rolling = false;
    _sel = null;
    _token++;
    return true;
  }

  void _store() {
    _sg.extra = {'g': _g.toJson(), 'h': _human};
    if (_g.over) _sg.result = '${[for (final w in _g.winners) _g.names[w]].join(' und ')} gewinnt';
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
      if (_humanTurn) return;
      await Future<void>.delayed(widget.aiDelay);
      if (!alive()) return;
      if (!_g.rolled) {
        await _doRoll(token);
        if (!alive()) return;
        continue;
      }
      if (_g.rollsLeft == 0) {
        await _aiScore(token);
        continue;
      }
      final hold = _g.aiHold();
      if (hold.every((h) => h)) {
        await _aiScore(token);
        continue;
      }
      setState(() => _g.held = hold);
      await Future<void>.delayed(widget.aiDelay);
      if (!alive()) return;
      await _doRoll(token);
    }
    if (alive() && _g.over) _finish();
  }

  Future<void> _aiScore(int token) async {
    final cat = _g.aiChoose();
    setState(() {
      _sel = cat;
    });
    await Future<void>.delayed(widget.aiDelay);
    if (_disposed || token != _token) return;
    setState(() {
      _last[_g.turn] = List.of(_g.dice);
      _g.choose(cat);
      _sel = null;
    });
    GameSound.play('piece', volume: 0.5);
    _save();
  }

  Future<void> _doRoll(int token) async {
    setState(() {
      _rolling = true;
      _throwNo++;
      if (_g.rollsLeft == 3) {
        for (var i = 0; i < 5; i++) {
          _order[i] = i;
        }
      }
    });
    GameSound.play('dice');
    await Future<void>.delayed(widget.rollTime);
    if (_disposed || token != _token) return;
    setState(() {
      _g.roll();
      _rolling = false;
      if (_sel != null && _g.scores[_g.turn][_sel!] != null) _sel = null;
    });
    _save();
  }

  Future<void> _tapRoll() async {
    if (!_canRoll) return;
    final token = ++_token;
    await _doRoll(token);
    if (_disposed || token != _token) return;
  }

  void _tapDie(int i) {
    if (!_canHold) return;
    setState(() => _g.toggleHold(i));
    _save();
  }

  void _commit() {
    final c = _sel;
    if (c == null || !_humanTurn || !_g.rolled || _rolling || _g.scores[_g.turn][c] != null) return;
    setState(() {
      _last[_g.turn] = List.of(_g.dice);
      _g.choose(c);
      _sel = null;
    });
    GameSound.play('piece', volume: 0.5);
    _save();
    if (_g.over) {
      _finish();
    } else {
      unawaited(_advance());
    }
  }

  void _finish() {
    if (_endShown || !_g.over) return;
    _endShown = true;
    _save();
    final winners = _g.winners;
    final winNames = [for (final w in winners) _g.names[w]];
    final humans = [for (var p = 0; p < _g.players; p++) if (_human[p]) _g.names[p]];
    final hasPc = _human.contains(false);
    final stats = GameStats.parse(stows.gameStats.value)..schebulonDone(humans: humans, winners: winNames, level: hasPc ? _g.level : null);
    stows.gameStats.value = stats.toJson();
    final ranking = [
      for (final p in (List.generate(_g.players, (i) => i)..sort((a, b) => _g.total(b).compareTo(_g.total(a))))) '${_g.names[p]}: ${_g.total(p)} Punkte',
    ];
    final humanWon = winners.any((w) => _human[w]);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      bool? again;
      final title = '${winNames.join(' und ')} ${winNames.length > 1 ? 'gewinnen' : 'gewinnt'}!';
      if (humanWon) {
        again = await showWinCelebration(context, title: title, lines: ranking, againKey: const Key('sb-again'));
      } else {
        again = await showHumanEnd(context, title: title, reason: ranking.join('\n'), againKey: const Key('sb-again'));
      }
      if (again == true && mounted) await _newGame();
    });
  }

  Future<void> _newGame() async {
    final o = await showNewSchebulonDialog(context);
    if (o == null || !mounted) return;
    if (!_g.over) _save();
    setState(() => _fresh(o));
    unawaited(_advance());
  }

  Future<void> _openSaved() async {
    final g = await showSavedGamesDialog(context, 'schebulon', currentId: _sg.id);
    if (g == null || !mounted) return;
    _save();
    if (_load(g)) {
      setState(() {});
      unawaited(_advance());
    }
  }

  // ------------------------------------------------------------------- Oberfläche

  String get _status {
    if (_g.over) return _g.note;
    final n = _g.names[_g.turn];
    if (_rolling) return '$n würfelt …';
    if (!_humanTurn) return _g.note.isEmpty ? '$n ist dran.' : '$n ist dran. (${_g.note})';
    if (!_g.rolled) return '$n: Tippe auf „Würfeln“.';
    if (_g.rollsLeft == 0) return '$n: Wähle ein Feld im Block.';
    return '$n: Würfel zum Behalten antippen, noch ${_g.rollsLeft} Wurf${_g.rollsLeft == 1 ? '' : 'e'} – oder Feld wählen.';
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= 760;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Schebulon'),
        actions: [
          _mirror.button(),
          PopupMenuButton<String>(
            key: const Key('sb-menu'),
            onSelected: (v) async {
              if (v == 'new') await _newGame();
              if (v == 'saved') await _openSaved();
              if (v == 'rules') await showGameRules(context, 'schebulon', 'Schebulon');
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'new', child: Text('Neues Spiel …')),
              PopupMenuItem(value: 'saved', child: Text('Gemerkte Partien …')),
              PopupMenuItem(value: 'rules', child: Text('Regeln')),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: _mirror.area(wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 6,
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(
                        children: [
                          _statusText(),
                          const SizedBox(height: 8),
                          Expanded(child: LayoutBuilder(builder: (_, b) => Center(child: _table(min(b.maxWidth, b.maxHeight))))),
                          const SizedBox(height: 8),
                          _buttons(),
                        ],
                      ),
                    ),
                  ),
                  Expanded(flex: 5, child: _block()),
                ],
              )
            : SingleChildScrollView(
                physics: _lockScroll ? const NeverScrollableScrollPhysics() : null,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    children: [
                      _statusText(),
                      const SizedBox(height: 6),
                      Listener(
                        onPointerDown: (_) => setState(() => _lockScroll = true),
                        onPointerUp: (_) => setState(() => _lockScroll = false),
                        onPointerCancel: (_) => setState(() => _lockScroll = false),
                        child: LayoutBuilder(builder: (_, b) => _table(min(b.maxWidth, size.height * 0.5))),
                      ),
                      const SizedBox(height: 6),
                      _buttons(),
                      const SizedBox(height: 8),
                      _block(),
                    ],
                  ),
                ),
              )),
      ),
    );
  }

  Widget _statusText() => Text(_status, key: const Key('sb-status'), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16));

  Widget _buttons() {
    final sel = _sel;
    final canCommit = sel != null && _humanTurn && _g.rolled && !_rolling;
    return Wrap(
      spacing: 10,
      runSpacing: 6,
      alignment: WrapAlignment.center,
      children: [
        FilledButton.icon(
          key: const Key('sb-roll'),
          onPressed: _canRoll ? _tapRoll : null,
          icon: const Icon(Icons.casino_outlined),
          label: Text(_g.rolled ? 'Würfeln (noch ${_g.rollsLeft})' : 'Würfeln'),
        ),
        FilledButton.tonalIcon(
          key: const Key('sb-commit'),
          onPressed: canCommit ? _commit : null,
          icon: const Icon(Icons.edit_note),
          label: Text(sel == null ? 'Feld wählen' : 'Eintragen: ${schebulonCats[sel]} (${_g.potential(sel)})'),
        ),
      ],
    );
  }

  /// Plätze am Tisch: 0 unten, 1 links, 2 oben, 3 rechts.
  List<int> get _sides {
    switch (_g.players) {
      case 1:
        return [0];
      case 2:
        return [0, 2];
      case 3:
        return [0, 1, 3];
      default:
        return [0, 1, 2, 3];
    }
  }

  static const _plate = 24.0;

  /// Position (linke obere Ecke) des Würfelplatzes [i] am Rand [side] eines Tisches der Größe [t].
  Offset _slot(int side, int i, double t, double d) {
    final g = d * 1.14;
    final along = t / 2 + (i - 2) * g - d / 2;
    const edge = _plate + 8;
    switch (side) {
      case 0:
        return Offset(along, t - edge - d - 12);
      case 2:
        return Offset(along, edge);
      case 1:
        return Offset(edge, along);
      default:
        return Offset(t - edge - d, along);
    }
  }

  Rect _tray(double t, double d) {
    final sides = _sides;
    final pad = _plate + 8 + d + 18;
    return Rect.fromLTRB(
      sides.contains(1) ? pad : 14,
      sides.contains(2) ? pad : 14,
      t - (sides.contains(3) ? pad : 14),
      t - (sides.contains(0) ? pad + 12 : 14),
    );
  }

  /// Wo ein geworfener Würfel auf der Tischmitte liegt (gleichmäßig verstreut, je Wurf anders).
  Offset _tossed(int i, Rect tray, double d) {
    const fx = [0.12, 0.68, 0.40, 0.10, 0.66];
    const fy = [0.12, 0.10, 0.42, 0.72, 0.70];
    final r = Random(_throwNo * 7919 + _g.turn * 131 + i * 17);
    final w = max(0.0, tray.width - d), h = max(0.0, tray.height - d);
    final x = (fx[i] * w + (r.nextDouble() - 0.5) * 0.14 * w).clamp(0.0, w);
    final y = (fy[i] * h + (r.nextDouble() - 0.5) * 0.14 * h).clamp(0.0, h);
    return Offset(tray.left + x, tray.top + y);
  }

  Widget _table(double side) {
    final t = side.isFinite && side > 120 ? side : 320.0;
    final d = (t * 0.105).clamp(26.0, 62.0);
    final sides = _sides;
    final tray = _tray(t, d);
    final active = _g.over ? null : _g.turn;
    final activeSide = active == null ? null : sides[active];
    final children = <Widget>[];

    // Filz und Rand
    children.add(Positioned.fill(
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: const Color(0xFF5D4037), width: 7),
          gradient: const RadialGradient(colors: [Color(0xFF388E3C), Color(0xFF1B5E20)], radius: 0.85),
          boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 10, offset: Offset(0, 4))],
        ),
      ),
    ));

    // Würfelmitte: hier landen die geworfenen Würfel. Durchwischen würfelt.
    children.add(Positioned.fromRect(
      rect: tray,
      child: GestureDetector(
        key: const Key('sb-tray'),
        behavior: HitTestBehavior.opaque,
        onPanEnd: (d) {
          if (d.velocity.pixelsPerSecond.distance > 450) unawaited(_tapRoll());
        },
        child: DragTarget<int>(
          onWillAcceptWithDetails: (_) => _canHold,
          onAcceptWithDetails: (dd) {
            if (_g.held[dd.data]) _tapDie(dd.data);
          },
          builder: (_, cand, __) => DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              color: cand.isNotEmpty ? const Color(0x33FFFFFF) : const Color(0x22000000),
              border: Border.all(color: const Color(0x44FFFFFF), width: 1.5),
            ),
            child: Center(
              child: !_g.rolled && _canRoll
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.swipe, color: Colors.white.withValues(alpha: 0.75), size: min(48, t * 0.11)),
                        const SizedBox(height: 4),
                        FittedBox(fit: BoxFit.scaleDown, child: Text('Durch die Mitte wischen', style: TextStyle(color: Colors.white.withValues(alpha: 0.8)))),
                      ],
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    ));

    // Plätze: Namensschild und Würfelsatz je Seite
    for (var p = 0; p < _g.players; p++) {
      final sd = sides[p];
      final isActive = p == active;
      children.add(_nameplate(p, sd, t, isActive));
      if (isActive) continue;
      for (var i = 0; i < 5; i++) {
        final o = _slot(sd, i, t, d);
        children.add(Positioned(
          left: o.dx,
          top: o.dy,
          width: d,
          height: d,
          child: Opacity(
            opacity: 0.6,
            child: Die3D(key: Key('sb-rest-$p-$i'), value: _last[p][i], size: d, rolling: false, color: _seatColors[p], body: _dieColors[i]),
          ),
        ));
      }
    }

    // Ablage des Spielers am Zug (zum Behalten)
    if (activeSide != null) {
      final first = _slot(activeSide, 0, t, d), last = _slot(activeSide, 4, t, d);
      final dock = Rect.fromLTRB(min(first.dx, last.dx), min(first.dy, last.dy), max(first.dx, last.dx) + d, max(first.dy, last.dy) + d + 14).inflate(7);
      children.add(Positioned.fromRect(
        rect: dock,
        child: DragTarget<int>(
          onWillAcceptWithDetails: (_) => _canHold,
          onAcceptWithDetails: (dd) {
            if (!_g.held[dd.data]) _tapDie(dd.data);
          },
          builder: (_, cand, __) => DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: cand.isNotEmpty ? const Color(0x44FFD54F) : const Color(0x18FFFFFF),
              border: Border.all(color: const Color(0x55FFD54F), width: 1.2),
            ),
          ),
        ),
      ));
      // Plätze der Ablage: hierhin lassen sich Würfel legen (auch leere Plätze).
      for (var sIdx = 0; sIdx < 5; sIdx++) {
        final o = _slot(activeSide, sIdx, t, d);
        children.add(Positioned(
          left: o.dx,
          top: o.dy,
          width: d,
          height: d + 14,
          child: DragTarget<int>(
            key: Key('sb-slot-$sIdx'),
            onWillAcceptWithDetails: (_) => _canArrange,
            onAcceptWithDetails: (dd) => _dropOnSlot(dd.data, sIdx),
            builder: (_, __, ___) => const SizedBox.expand(),
          ),
        ));
      }
      // Die fünf Würfel des Spielers am Zug: liegen in der Ablage oder in der Mitte.
      for (var i = 0; i < 5; i++) {
        final inDock = !_g.rolled || _g.held[i];
        final spot = inDock ? _slot(activeSide, _order.indexOf(i), t, d) : _tossed(i, tray, d);
        final face = _g.rolled ? _g.dice[i] : _last[_g.turn][i];
        final held = _g.rolled && _g.held[i];
        Widget die = SizedBox(
          width: d,
          height: d,
          child: Die3D(
            key: Key('sb-die-face-$i'),
            value: face,
            size: d,
            rolling: _rolling && !_g.held[i],
            color: _seatColors[_g.turn.clamp(0, 3)],
            body: _dieColors[i],
            ring: _canHold && !_g.held[i],
          ),
        );
        Widget core = GestureDetector(
          key: Key('sb-die-$i'),
          onTap: () => _tapDie(i),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              die,
              SizedBox(width: d, height: 14, child: FittedBox(fit: BoxFit.scaleDown, child: Text(held ? 'behalten' : '', style: const TextStyle(fontSize: 11, color: Colors.white)))),
            ],
          ),
        );
        if (_canHold || (_canArrange && _g.held[i])) {
          core = Draggable<int>(
            data: i,
            maxSimultaneousDrags: 1,
            feedback: Material(
              color: Colors.transparent,
              child: SizedBox(width: d * 1.15, height: d * 1.15, child: Die3D(value: face, size: d * 1.15, rolling: false, color: _seatColors[_g.turn.clamp(0, 3)], body: _dieColors[i])),
            ),
            childWhenDragging: Opacity(opacity: 0.25, child: die),
            child: core,
          );
        }
        if (inDock && _g.rolled) {
          final slotOfDie = _order.indexOf(i);
          final inner = core;
          core = DragTarget<int>(
            onWillAcceptWithDetails: (_) => _canArrange,
            onAcceptWithDetails: (dd) => _dropOnSlot(dd.data, slotOfDie),
            builder: (_, __, ___) => inner,
          );
        }
        children.add(AnimatedPositioned(
          key: Key('sb-pos-$i'),
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOutBack,
          left: spot.dx,
          top: spot.dy,
          width: d,
          height: d + 14,
          child: core,
        ));
      }
    }

    return Center(
      child: SizedBox(
        key: const Key('sb-table'),
        width: t,
        height: t,
        child: Stack(clipBehavior: Clip.none, children: children),
      ),
    );
  }

  Widget _nameplate(int p, int side, double t, bool active) {
    final color = _seatColors[p.clamp(0, 3)];
    final label = '${_g.names[p]} · ${_g.total(p)}';
    Widget plate = Container(
      height: _plate,
      constraints: BoxConstraints(maxWidth: t * 0.5),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: active ? Colors.amberAccent : Colors.black45, width: active ? 3 : 1),
        boxShadow: active ? const [BoxShadow(color: Color(0x99FFD54F), blurRadius: 10)] : null,
      ),
      alignment: Alignment.center,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(label, style: TextStyle(fontWeight: FontWeight.bold, color: color.computeLuminance() > 0.5 ? Colors.black87 : Colors.white)),
      ),
    );
    switch (side) {
      case 0:
        return Positioned(left: 0, right: 0, bottom: 4, child: Center(child: plate));
      case 2:
        // Die Namen lesen sich von außen: wer am Tisch gegenübersitzt, sieht seinen Namen aufrecht.
        return Positioned(left: 0, right: 0, top: 4, child: Center(child: RotatedBox(quarterTurns: 2, child: plate)));
      case 1:
        return Positioned(left: 4, top: 0, bottom: 0, child: Center(child: RotatedBox(quarterTurns: 1, child: plate)));
      default:
        return Positioned(right: 4, top: 0, bottom: 0, child: Center(child: RotatedBox(quarterTurns: 3, child: plate)));
    }
  }

  /// Der Aufschreibzettel: liniertes Papier mit Tinte.
  Widget _block() {
    final scheme = Theme.of(context).colorScheme;
    final n = _g.players;
    const ink = Color(0xFF1A237E);
    const line = Color(0x6690CAF9);
    const paper = Color(0xFFFFF8E1);

    Widget cell(Widget child, {Color? bg, VoidCallback? onTap, Key? key, double flex = 1, Alignment align = Alignment.center}) {
      return Expanded(
        flex: (flex * 10).round(),
        child: InkWell(
          key: key,
          onTap: onTap,
          child: Container(
            height: 38,
            alignment: align,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(color: bg, border: const Border(bottom: BorderSide(color: line))),
            child: child,
          ),
        ),
      );
    }

    Widget row(String label, Widget Function(int p) at, {bool bold = false, Color? tint}) {
      return Row(
        children: [
          cell(Text(label, style: TextStyle(fontWeight: bold ? FontWeight.bold : FontWeight.normal), overflow: TextOverflow.ellipsis), flex: 2.4, align: Alignment.centerLeft, bg: tint),
          for (var p = 0; p < n; p++) cell(at(p), bg: p == _g.turn && !_g.over ? const Color(0x33FFD54F) : tint),
        ],
      );
    }

    Widget section(String title) => Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 2),
      child: Text(title, style: const TextStyle(fontSize: 12, letterSpacing: 1.2, color: Color(0xFF8D6E63), fontStyle: FontStyle.normal)),
    );

    Widget catRow(int c) {
      return Row(
        children: [
          cell(
            Tooltip(message: schebulonCatHelp[c], child: Text(schebulonCats[c], overflow: TextOverflow.ellipsis)),
            flex: 2.4,
            align: Alignment.centerLeft,
          ),
          for (var p = 0; p < n; p++)
            () {
              final v = _g.scores[p][c];
              final mine = p == _g.turn && !_g.over;
              final canPick = mine && _humanTurn && _g.rolled && !_rolling && v == null;
              final selected = canPick && _sel == c;
              Widget content;
              if (v != null) {
                content = Text('$v', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17));
              } else if (canPick) {
                content = Text('${_g.potential(c)}', style: TextStyle(color: selected ? scheme.onPrimary : const Color(0x881A237E)));
              } else {
                content = const Text('');
              }
              return cell(
                content,
                key: canPick ? Key('sb-cell-$c') : null,
                onTap: canPick ? () => setState(() => _sel = c) : null,
                bg: selected ? scheme.primary : (mine ? const Color(0x33FFD54F) : null),
              );
            }(),
        ],
      );
    }

    final sums = const Color(0x1A5D4037);
    return Padding(
      padding: const EdgeInsets.all(8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: paper,
          borderRadius: BorderRadius.circular(6),
          boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 8, offset: Offset(2, 4))],
          border: const Border(left: BorderSide(color: Color(0xAAE57373), width: 3)),
        ),
        child: DefaultTextStyle(
          style: const TextStyle(color: ink, fontFamily: 'serif', fontStyle: FontStyle.italic, fontSize: 15),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Center(child: Text('Schebulon-Zettel', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, decoration: TextDecoration.underline, decorationColor: Color(0x88E57373)))),
                const SizedBox(height: 6),
                Row(
                  children: [
                    cell(const Text(''), flex: 2.4),
                    for (var p = 0; p < n; p++)
                      cell(
                        FittedBox(fit: BoxFit.scaleDown, child: Text(_g.names[p], style: TextStyle(fontWeight: FontWeight.bold, color: _seatColors[p].computeLuminance() > 0.6 ? const Color(0xFF8D6E63) : _seatColors[p]))),
                        bg: p == _g.turn && !_g.over ? const Color(0x33FFD54F) : null,
                      ),
                  ],
                ),
                section('OBERER BLOCK'),
                for (var c = 0; c < 6; c++) catRow(c),
                row('Zwischensumme', (p) => Text('${_g.upper(p)}'), tint: sums),
                row('Bonus (ab 63)', (p) => Text(_g.bonus(p) > 0 ? '+${_g.bonus(p)}' : '–'), tint: sums),
                section('UNTERER BLOCK'),
                for (var c = 6; c < 13; c++) catRow(c),
                row('Summe', (p) => Text('${_g.total(p)}', key: Key('sb-total-$p'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)), bold: true, tint: const Color(0x33FFD54F)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
