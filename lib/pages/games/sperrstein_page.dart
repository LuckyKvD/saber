import 'dart:async';
import 'package:saber/components/second_screen/screen_mirror.dart';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/figure_images.dart';
import 'package:saber/data/games/computer_names.dart';
import 'package:saber/data/games/game_sound.dart';
import 'package:saber/data/games/game_stats.dart';
import 'package:saber/data/games/saved_games.dart';
import 'package:saber/data/games/sperrstein.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/ai_hand.dart';
import 'package:saber/pages/games/die3d.dart';
import 'package:saber/pages/games/duel_common.dart';
import 'package:saber/pages/games/figure_image.dart';
import 'package:saber/pages/games/game_rules.dart';
import 'package:saber/pages/games/win_celebration.dart';

const _seatColors = [Color(0xFFE53935), Color(0xFF1E88E5), Color(0xFFFDD835), Color(0xFF43A047)];
const _seatNames = ['Rot', 'Blau', 'Gelb', 'Grün'];

/// Höhe des Spielfelds in Feldbreiten: 13 Reihen Brett, darunter die Häuser (mit Namen) und der Würfel.
const _boardRows = 15.4;

/// Feldbreite, in der das Brett gebaut wird. Auf den Bildschirm wird es nur skaliert und gedreht,
/// damit Figuren beim Drehen und Größerwerden nicht hinterherrutschen.
const _c0 = 84.0;

/// Höhe der Hinweiszeile unter dem Brett im Tisch-Modus (in Feldbreiten).
const _bandRows = 1.0;

/// Linke Kante der Häuser (je 2 Felder breit) in Feldbreiten.
const _yardX = [0.0, 2.2, 6.8, 9.0];

/// Obere Kante der Häuser in Feldbreiten.
const _yardTop = 13.15;

/// Höhe eines Hauses in Feldbreiten: oben der Name, darunter 2 × 2 Plätze.
const _yardHeight = 2.25;

/// Einstellung eines Sitzes im Dialog: 0 aus, 1 Mensch, 2 Computer.
class NewSperrstein {
  NewSperrstein({required this.cfg, required this.names, required this.table, required this.name, this.level = 2});

  final List<int> cfg;
  final List<String> names;
  final bool table;
  final String name;
  final int level;
}

Future<NewSperrstein?> showNewSperrsteinDialog(BuildContext context) {
  final cfg = [1, 2, 2, 2];
  final names = [for (var i = 0; i < 4; i++) TextEditingController(text: i == 0 ? 'Spieler 1' : ComputerNames.ludoName(i))];
  final game = TextEditingController(text: duelDefaultName('Sperrstein'));
  var table = false;
  var level = stows.duelLevel.value.clamp(1, 3).toInt();
  return showDialog<NewSperrstein>(
    useRootNavigator: false,
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setS) {
        final active = cfg.where((e) => e != 0).length;
        final humans = cfg.where((e) => e == 1).length;
        final ok = active >= 2 && humans >= 1;
        return AlertDialog(
          key: const Key('new-sperr-dialog'),
          title: const Text('Neues Spiel: Sperrstein'),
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
                              key: Key('sperr-seat-$i'),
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
                  if (cfg[i] != 0)
                    TextField(
                      contextMenuBuilder: federContextMenu,
                      key: Key('sperr-name-$i'),
                      controller: names[i],
                      maxLength: 14,
                      decoration: InputDecoration(labelText: 'Name (${_seatNames[i]})', counterText: ''),
                    ),
                if (cfg.contains(2))
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text('Computer:'),
                        for (var l = 1; l <= 3; l++) ChoiceChip(key: Key('sperr-level-$l'), label: Text(duelLevelName(l)), selected: level == l, onSelected: (_) => setS(() => level = l)),
                      ],
                    ),
                  ),
                SwitchListTile(
                  key: const Key('sperr-table'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Tablet liegt zwischen den Spielern'),
                  subtitle: const Text('Das Brett dreht sich zum Spieler am Zug (bei mindestens zwei Menschen)'),
                  value: table,
                  onChanged: (v) => setS(() => table = v),
                ),
                TextField(contextMenuBuilder: federContextMenu, key: const Key('sperr-game-name'), controller: game, maxLength: 30, decoration: const InputDecoration(labelText: 'Name der Partie')),
                if (!ok) const Text('Mindestens zwei Spieler, davon ein Mensch.', style: TextStyle(color: Colors.redAccent)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Abbrechen')),
            FilledButton(
              key: const Key('new-sperr-ok'),
              onPressed: ok
                  ? () => Navigator.pop(
                      c,
                      NewSperrstein(
                        cfg: List.of(cfg),
                        names: [for (var i = 0; i < 4; i++) names[i].text.trim().isEmpty ? _seatNames[i] : names[i].text.trim()],
                        table: table,
                        level: level,
                        name: game.text.trim().isEmpty ? duelDefaultName('Sperrstein') : game.text.trim(),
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

/// Sperrstein für 1–4 Menschen und Computer. Die Partie wird nach jedem Zug gemerkt.
class SperrsteinPage extends StatefulWidget {
  const SperrsteinPage({super.key, this.seed, this.resumeLast = true, this.aiDelay = const Duration(milliseconds: 1100), this.rollTime = const Duration(milliseconds: 1200)});

  final int? seed;
  final bool resumeLast;

  /// Pause des Computers zwischen Würfeln und Ziehen (damit man folgen kann).
  final Duration aiDelay;

  /// Dauer der Würfel-Animation.
  final Duration rollTime;

  @override
  State<SperrsteinPage> createState() => _SperrsteinPageState();
}

class _SperrsteinPageState extends State<SperrsteinPage> with WidgetsBindingObserver {
  final _mirror = ScreenMirror();

  late Sperrstein _g;
  late SavedGame _sg;
  late List<bool> _human;
  var _rolling = false;
  var _face = 1;
  var _token = 0;
  var _disposed = false;
  var _endShown = false;
  final _rnd = Random();

  /// Gewählte Figur (zeigt ihre Zielfelder).
  int? _sel;

  /// Drehung des Bretts in Vierteldrehungen im Uhrzeigersinn (läuft weiter, damit die Animation kurz bleibt).
  var _viewQ = 0;

  /// Erst nach „Starten“ im Dialog läuft eine Partie. Bis dahin steht nur ein Platzhalter-Brett im Hintergrund.
  var _started = false;

  bool get _humanTurn => _human[_g.turn];
  bool get _canRoll => _started && !_g.over && !_g.placing && !_rolling && _g.roll == null && _humanTurn;
  bool get _canPick => _started && !_g.over && !_g.placing && !_rolling && _g.roll != null && _g.options.isNotEmpty && _humanTurn;
  bool get _canPlace => _started && !_g.over && _g.placing && _humanTurn;
  int get _humans => _g.seats.where((s) => _human[s]).length;

  /// Brett dreht sich zum Spieler am Zug: nur am Tisch mit mindestens zwei Menschen.
  bool get _rotates => _started && _sg.mode == 'table' && _humans >= 2;

  /// Vierteldrehungen, mit denen die Unterkante des Bretts zum Platz von [seat] zeigt: 0 unten, 1 links, 2 oben, 3 rechts.
  int _sideOf(int seat) {
    final humans = [for (final s in _g.seats) if (_human[s]) s];
    final i = humans.indexOf(seat);
    if (i < 0) return _viewQ % 4;
    const two = [0, 2];
    const three = [0, 1, 3];
    const four = [0, 1, 2, 3];
    final sides = humans.length >= 4 ? four : (humans.length == 3 ? three : two);
    return sides[i];
  }

  /// Dreht das Brett auf kürzestem Weg zum Spieler am Zug.
  void _syncView() {
    if (!_rotates || _g.over || !_humanTurn) return;
    var d = ((_sideOf(_g.turn) - _viewQ) % 4 + 4) % 4;
    if (d == 3) d = -1;
    _viewQ += d;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final last = widget.resumeLast ? _resumable() : null;
    if (last != null && _load(last)) {
      _started = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_advance()));
    } else {
      _fresh(NewSperrstein(cfg: [1, 2, 2, 2], names: ['Spieler 1', ComputerNames.ludoName(1), ComputerNames.ludoName(2), ComputerNames.ludoName(3)], table: false, name: duelDefaultName('Sperrstein')));
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_askStart()));
    }
  }

  /// Die zuletzt offene Partie, sonst die zuletzt gespielte unfertige aus der Liste
  /// (so bleibt eine unterbrochene Familienpartie erreichbar, auch wenn danach eine andere zu Ende gespielt wurde).
  SavedGame? _resumable() {
    final last = SavedGames.last('sperrstein');
    if (last != null && !last.finished) return last;
    final open = SavedGames.all(game: 'sperrstein').where((g) => !g.finished).toList()..sort((a, b) => b.updated.compareTo(a.updated));
    return open.isEmpty ? null : open.first;
  }

  /// Beim Öffnen ohne laufende Partie: erst fragen, wer mitspielt. Abbrechen führt zurück zur Spieleübersicht.
  Future<void> _askStart() async {
    if (!mounted) return;
    final o = await showNewSperrsteinDialog(context);
    if (!mounted) return;
    if (o == null) {
      await Navigator.of(context).maybePop();
      return;
    }
    setState(() {
      _fresh(o);
      _started = true;
    });
    unawaited(_advance());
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

  void _fresh(NewSperrstein o) {
    final seats = [for (var i = 0; i < 4; i++) if (o.cfg[i] != 0) i];
    _g = Sperrstein(seats, seed: widget.seed, names: o.names)..level = o.level;
    _human = [for (var i = 0; i < 4; i++) o.cfg[i] == 1];
    _sg = SavedGame(id: SavedGames.newId(), game: 'sperrstein', name: o.name, mode: o.table ? 'table' : 'normal');
    _endShown = false;
    _rolling = false;
    _sel = null;
    _viewQ = 0;
    _token++;
    _store();
  }

  bool _load(SavedGame g) {
    final x = g.extra;
    if (x == null) return false;
    final game = x['g'];
    final h = x['h'];
    if (game is! Map || h is! List || h.length != 4) return false;
    final loaded = Sperrstein.fromJson(Map<String, dynamic>.from(game), seed: widget.seed);
    if (loaded == null) return false;
    _g = loaded;
    _human = [for (final e in h) e == true];
    _sg = g;
    _endShown = g.finished;
    _rolling = false;
    _sel = null;
    _viewQ = 0;
    _token++;
    return true;
  }

  void _store() {
    _sg.extra = {'g': _g.toJson(), 'h': _human};
    if (_g.over) _sg.result = '${_g.names[_g.winner!]} gewinnt';
  }

  void _save() {
    if (!_started) return;
    _store();
    SavedGames.upsert(_sg);
  }

  /// Läuft, bis ein Mensch etwas tun muss oder die Partie zu Ende ist.
  Future<void> _advance() async {
    if (!_started) return;
    final token = ++_token;
    bool alive() => !_disposed && token == _token && mounted;
    while (alive() && !_g.over) {
      if (_g.placing) {
        if (_humanTurn) return; // wartet auf das Feld für den Sperrstein
        await Future<void>.delayed(widget.aiDelay);
        if (!alive()) return;
        setState(() => _g.place(_g.aiPlace()));
        GameSound.play('piece', volume: 0.55);
        _save();
        continue;
      }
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
      if (_humanTurn) return; // wartet auf die Wahl von Figur und Feld
      await Future<void>.delayed(widget.aiDelay);
      if (!alive()) return;
      final m = _g.aiMove();
      setState(() => _g.move(m.$1, m.$2));
      GameSound.play('piece', volume: _g.note.contains('schlägt') ? 0.9 : 0.55);
      _save();
    }
    if (alive() && _g.over) _finish();
  }

  Future<void> _doRoll(int token) async {
    setState(() {
      _rolling = true;
      _sel = null;
    });
    GameSound.play('dice');
    const steps = 14;
    for (var i = 0; i < steps; i++) {
      await Future<void>.delayed(widget.rollTime ~/ steps);
      if (_disposed || token != _token) return;
      setState(() {
        _face = _rnd.nextInt(6) + 1;
      });
    }
    setState(() {
      _g.rollDie();
      _face = _g.roll!;
      _rolling = false;
      // Gibt es nur eine Figur (oder lauter gleiche im Haus), ist sie schon gewählt.
      final distinct = {for (final i in _g.options) _g.pos[_g.turn][i] == -1 ? -1 : i};
      _sel = _humanTurn && distinct.length == 1 ? _g.options.first : null;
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

  void _tapPiece(int seat, int i) {
    if (!_canPick || seat != _g.turn || !_g.options.contains(i)) return;
    setState(() => _sel = _sel == i ? null : i);
  }

  void _moveTo(int node) {
    final piece = _sel;
    if (!_canPick || piece == null || !_g.targets(piece).contains(node)) return;
    setState(() {
      _g.move(piece, node);
      _sel = null;
    });
    GameSound.play('piece', volume: _g.note.contains('schlägt') ? 0.9 : 0.55);
    _save();
    unawaited(_advance());
  }

  void _placeAt(int node) {
    if (!_canPlace || !_g.freeSpots().contains(node)) return;
    setState(() => _g.place(node));
    GameSound.play('piece', volume: 0.55);
    _save();
    unawaited(_advance());
  }

  void _finish() {
    if (_endShown || !_g.over) return;
    _endShown = true;
    _save();
    final w = _g.winner!;
    final humans = [for (final s in _g.seats) if (_human[s]) _g.names[s]];
    final hasPc = _g.seats.any((s) => !_human[s]);
    final stats = GameStats.parse(stows.gameStats.value)..sperrDone(humans: humans, winner: _human[w] ? _g.names[w] : null, level: hasPc ? _g.level : null);
    stows.gameStats.value = stats.toJson();
    final rec = stats.duels['sperrP:${_g.names[w]}'];
    final lv = hasPc ? ' (Computer: ${duelLevelName(_g.level)})' : '';
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      bool? again;
      if (_human[w]) {
        again = await showWinCelebration(
          context,
          title: '${_g.names[w]} gewinnt!',
          badge: rec != null && rec.streak >= 2 ? '${rec.streak} Siege in Folge!' : null,
          lines: ['${_g.names[w]} hat das Ziel erreicht$lv.', if (rec != null) '${_g.names[w]}: ${rec.won} Siege aus ${rec.played} Partien'],
          againKey: const Key('sperr-again'),
        );
      } else {
        again = await showHumanEnd(context, title: '${_g.names[w]} gewinnt', reason: '${_g.names[w]} hat das Ziel erreicht$lv.', againKey: const Key('sperr-again'));
      }
      if (again == true && mounted) await _newGame();
    });
  }

  Future<void> _newGame() async {
    final o = await showNewSperrsteinDialog(context);
    if (o == null || !mounted) return;
    if (!_g.over) _save();
    setState(() {
      _fresh(o);
      _started = true;
    });
    unawaited(_advance());
  }

  Future<void> _openSaved() async {
    final g = await showSavedGamesDialog(context, 'sperrstein', currentId: _sg.id);
    if (g == null || !mounted) return;
    _save();
    if (_load(g)) {
      setState(() => _started = true);
      unawaited(_advance());
    }
  }

  String _status() {
    final name = _g.names[_g.turn];
    if (!_started) return 'Wähle, wer mitspielt.';
    if (_g.over) return _g.note;
    if (_canPlace) return '$name: Setze den Sperrstein auf ein freies Feld.';
    if (_canRoll) return '$name: Tippe auf den Würfel.';
    if (_canPick) return _sel == null ? '$name: Tippe eine leuchtende Figur an.' : '$name: Tippe ein Zielfeld an.';
    return _g.note;
  }

  @override
  Widget build(BuildContext context) {
    _syncView();
    final status = _status();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sperrstein'),
        actions: [
          _mirror.button(),
          IconButton(
            key: const Key('sperr-roll'),
            tooltip: 'Würfeln',
            icon: const Icon(Icons.casino_outlined),
            onPressed: _canRoll ? _tapDie : null,
          ),
          PopupMenuButton<String>(
            key: const Key('sperr-menu'),
            onSelected: (v) async {
              if (v == 'new') await _newGame();
              if (v == 'saved') await _openSaved();
              if (v == 'rules') await showGameRules(context, 'sperrstein', 'Sperrstein');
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
      body: SafeArea(child: _mirror.area(_rotates ? _rotatingBody(status) : _fixedBody(status), background: const Color(0xFF2B2118))),
    );
  }

  TextStyle get _statusStyle => const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16);

  Widget _fixedBody(String status) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(10),
          child: Text(status, key: const Key('sperr-status'), textAlign: TextAlign.center, style: _statusStyle),
        ),
        Expanded(child: LayoutBuilder(builder: (context, box) => _stage(box.biggest, table: false, status: status))),
      ],
    );
  }

  Widget _rotatingBody(String status) => LayoutBuilder(builder: (context, box) => _stage(box.biggest, table: true, status: status));

  /// Das Brett wird in fester Größe gebaut und nur gedreht und skaliert, so groß, wie der Platz es zulässt.
  /// Im Querformat liegt es von selbst quer; am Tisch dreht es sich zum Spieler am Zug.
  Widget _stage(Size area, {required bool table, required String status}) {
    final landscape = area.width > area.height * 1.15;
    final q = table ? _viewQ : (landscape ? 1 : 0);
    final odd = q.isOdd;
    final band = table ? _bandRows : 0.0;
    // Platz, den das gedrehte Brett auf dem Bildschirm braucht, in Feldbreiten.
    final fw = odd ? _boardRows + band : SperrBoard.cols.toDouble();
    final fh = odd ? SperrBoard.cols.toDouble() : _boardRows + band;
    final c = max(1.0, min((area.width - 8) / fw, (area.height - 8) / fh));
    final scale = c / _c0;
    return Center(
      child: SizedBox(
        width: area.width,
        height: area.height,
        child: OverflowBox(
          minWidth: 0,
          minHeight: 0,
          maxWidth: double.infinity,
          maxHeight: double.infinity,
          child: AnimatedScale(
            scale: scale,
            duration: GameTempo.ms(600),
            curve: Curves.easeInOut,
            child: AnimatedRotation(
              key: table ? const Key('sperr-rotation') : null,
              turns: q / 4,
              duration: GameTempo.ms(600),
              curve: Curves.easeInOut,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(width: _c0 * SperrBoard.cols, height: _c0 * _boardRows, child: _board(_c0, names: !(odd && !table))),
                  if (table)
                    SizedBox(
                      width: _c0 * SperrBoard.cols,
                      height: _c0 * band,
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(status, key: const Key('sperr-status'), textAlign: TextAlign.center, style: _statusStyle.copyWith(fontSize: _c0 * 0.4)),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Offset _nodeCenter(int n, double c) {
    final (x, y) = sperrBoard.xy[n];
    return Offset((x + 0.5) * c, (12 - y + 0.5) * c);
  }

  Offset _slotCenter(int seat, int i, double c) => Offset((_yardX[seat] + 0.55 + (i % 2) * 0.9) * c, (_yardTop + 0.9 + (i ~/ 2) * 0.9) * c);

  Widget _board(double c, {bool names = true}) {
    final skin = BoardSkin.usable('brett_sperrstein');
    final children = <Widget>[
      if (skin) Positioned.fill(child: ClipRRect(borderRadius: BorderRadius.circular(c * 0.4), child: const BoardSkin(name: 'brett_sperrstein'))),
      Positioned.fill(child: CustomPaint(painter: _BoardPainter(_g.seats, _g.turn, _g.over, skin: skin))),
    ];
    // Sperrsteine
    for (final n in _g.barriers) {
      final p = _nodeCenter(n, c);
      children.add(
        Positioned(
          key: Key('sperr-stone-$n'),
          left: p.dx - c * 0.42,
          top: p.dy - c * 0.42,
          width: c * 0.84,
          height: c * 0.84,
          child: IgnorePointer(
            child: FigureImage(name: 'sperr_stein', size: c * 0.84, scale: 1.45, fallback: const _Stone()),
          ),
        ),
      );
    }
    // Figuren
    for (final s in _g.seats) {
      for (var i = 0; i < 4; i++) {
        final pos = _g.pos[s][i];
        final p = pos == -1 ? _slotCenter(s, i, c) : _nodeCenter(pos, c);
        final movable = _canPick && s == _g.turn && _g.options.contains(i);
        final selected = movable && _sel == i;
        children.add(
          AnimatedPositioned(
            key: Key('sperr-piece-$s-$i'),
            duration: GameTempo.ms(600),
            curve: Curves.easeInOut,
            left: p.dx - c * 0.39,
            top: p.dy - c * 0.39,
            width: c * 0.78,
            height: c * 0.78,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: movable ? () => _tapPiece(s, i) : null,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  if (movable && stows.figureStyle.value == 1)
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(shape: BoxShape.circle, color: Color(selected ? 0x99FFFFFF : 0x55FFFFFF), boxShadow: [BoxShadow(color: Colors.white70, blurRadius: selected ? 16 : 10, spreadRadius: selected ? 5 : 3)]),
                      ),
                    ),
                  FigureImage(name: FigureImages.ludoName(s, i), size: c * 0.78, scale: 1.7, fallback: _Pawn(color: _seatColors[s], glow: movable, selected: selected)),
                ],
              ),
            ),
          ),
        );
      }
    }
    // Zielfelder der gewählten Figur
    if (_canPick && _sel != null) {
      for (final n in _g.targets(_sel!)) {
        final p = _nodeCenter(n, c);
        children.add(
          Positioned(
            key: Key('sperr-target-$n'),
            left: p.dx - c * 0.45,
            top: p.dy - c * 0.45,
            width: c * 0.9,
            height: c * 0.9,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _moveTo(n),
              child: DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0x44FFFFFF), border: Border.all(color: Colors.white, width: 3))),
            ),
          ),
        );
      }
    }
    // freie Felder für den genommenen Sperrstein
    if (_canPlace) {
      for (final n in _g.freeSpots()) {
        final p = _nodeCenter(n, c);
        children.add(
          Positioned(
            key: Key('sperr-spot-$n'),
            left: p.dx - c * 0.34,
            top: p.dy - c * 0.34,
            width: c * 0.68,
            height: c * 0.68,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _placeAt(n),
              child: DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0x33000000), border: Border.all(color: Colors.white, width: 2))),
            ),
          ),
        );
      }
    }
    // Würfel in der Mitte unten
    final mine = !_g.over && !_g.placing;
    children.add(
      Positioned(
        left: 4.3 * c,
        top: _yardTop * c,
        width: 2.4 * c,
        height: _yardHeight * c,
        child: GestureDetector(
          key: const Key('sperr-die'),
          behavior: HitTestBehavior.opaque,
          onTap: _canRoll ? _tapDie : null,
          child: Center(
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 200),
              opacity: mine ? 1 : 0.3,
              child: Die3D(key: const Key('sperr-die-face'), value: mine ? _face : 6, size: c * 1.6, rolling: mine && _rolling, color: _seatColors[_g.turn], ring: _canRoll),
            ),
          ),
        ),
      ),
    );
    // Namen oben im Haus (beim quer liegenden Brett im Querformat weggelassen, sie stünden auf der Seite)
    if (names) {
      for (final s in _g.seats) {
        final turn = s == _g.turn && !_g.over;
        children.add(
          Positioned(
            left: _yardX[s] * c,
            top: _yardTop * c,
            width: 2.0 * c,
            height: 0.45 * c,
            child: Center(
              child: Text(
                _g.names[s],
                key: Key('sperr-name-label-$s'),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.black,
                  fontWeight: turn ? FontWeight.w900 : FontWeight.w600,
                  fontSize: c * 0.32,
                  shadows: const [Shadow(color: Colors.white, blurRadius: 4), Shadow(color: Colors.white, offset: Offset(1, 1)), Shadow(color: Colors.white, offset: Offset(-1, -1))],
                ),
              ),
            ),
          ),
        );
      }
    }
    return Stack(clipBehavior: Clip.none, children: children);
  }
}

class _Pawn extends StatelessWidget {
  const _Pawn({required this.color, required this.glow, required this.selected});

  final Color color;
  final bool glow;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [Color.lerp(color, Colors.white, 0.45)!, color, Color.lerp(color, Colors.black, 0.35)!], stops: const [0, 0.55, 1], center: const Alignment(-0.35, -0.35)),
        border: Border.all(color: glow ? Colors.white : Colors.black87, width: selected ? 4 : (glow ? 3 : 1.5)),
        boxShadow: [BoxShadow(color: glow ? Colors.white70 : Colors.black45, blurRadius: glow ? 9 : 3, spreadRadius: glow ? 2 : 0, offset: glow ? Offset.zero : const Offset(1, 2))],
      ),
    );
  }
}

/// Selbst gezeichneter Sperrstein, solange kein Bild eingelesen ist.
class _Stone extends StatelessWidget {
  const _Stone();

  @override
  Widget build(BuildContext context) => const CustomPaint(painter: _StonePainter());
}

class _StonePainter extends CustomPainter {
  const _StonePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final body = RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.2, h * 0.08, w * 0.6, h * 0.84), Radius.circular(w * 0.16));
    canvas.drawShadow(Path()..addRRect(body), Colors.black, 3, false);
    canvas.drawRRect(body, Paint()..color = const Color(0xFFF5F0E6));
    canvas.save();
    canvas.clipRRect(body);
    final stripe = Paint()..color = const Color(0xFFD32F2F);
    for (var i = -2; i < 5; i++) {
      final x = w * 0.2 + i * w * 0.3;
      final path = Path()
        ..moveTo(x, h * 0.92)
        ..lineTo(x + w * 0.15, h * 0.92)
        ..lineTo(x + w * 0.15 + h * 0.84 * 0.5, h * 0.08)
        ..lineTo(x + h * 0.84 * 0.5, h * 0.08)
        ..close();
      canvas.drawPath(path, stripe);
    }
    canvas.restore();
    canvas.drawRRect(body, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = const Color(0xFF5D1010));
  }

  @override
  bool shouldRepaint(_StonePainter old) => false;
}

class _BoardPainter extends CustomPainter {
  _BoardPainter(this.active, this.turn, this.over, {this.skin = false});

  /// Mit Brettbild: kein Grundton, dafür hellere Wege mit dunklem Rand, damit sie auf dem Stein gut zu sehen sind.
  final bool skin;
  final List<int> active;
  final int turn;
  final bool over;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.width / SperrBoard.cols;
    final b = sperrBoard;
    Offset ctr(int n) {
      final (x, y) = b.xy[n];
      return Offset((x + 0.5) * c, (12 - y + 0.5) * c);
    }

    if (!skin) canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(c * 0.4)), Paint()..color = const Color(0xFFD9BE8A));
    // Wege
    final road = Paint()
      ..color = skin ? const Color(0xFFE9D7A8) : const Color(0xFF9C7B4A)
      ..strokeWidth = c * (skin ? 0.2 : 0.16)
      ..strokeCap = StrokeCap.round;
    final casing = Paint()
      ..color = Colors.black.withValues(alpha: 0.7)
      ..strokeWidth = c * 0.3
      ..strokeCap = StrokeCap.round;
    for (var n = 0; n < b.adj.length; n++) {
      for (final m in b.adj[n]) {
        if (m > n && skin) canvas.drawLine(ctr(n), ctr(m), casing);
      }
    }
    for (var n = 0; n < b.adj.length; n++) {
      for (final m in b.adj[n]) {
        if (m > n) canvas.drawLine(ctr(n), ctr(m), road);
      }
    }
    // Häuser und ihre Verbindung zum Startfeld
    for (var s = 0; s < 4; s++) {
      final on = active.contains(s);
      final base = on ? _seatColors[s] : Colors.grey;
      final x0 = _yardX[s] * c;
      canvas.drawLine(Offset(x0 + c, _yardTop * c), ctr(b.start[s]), Paint()..color = base.withValues(alpha: on ? 0.8 : 0.3)..strokeWidth = c * 0.12..strokeCap = StrokeCap.round);
      final rect = RRect.fromRectAndRadius(Rect.fromLTWH(x0 + c * 0.05, _yardTop * c, c * 1.9, c * _yardHeight), Radius.circular(c * 0.3));
      canvas.drawRRect(rect, Paint()..color = base.withValues(alpha: on ? (skin ? 0.8 : 0.55) : 0.3));
      if (on && s == turn && !over) canvas.drawRRect(rect, Paint()..style = PaintingStyle.stroke..strokeWidth = c * 0.1..color = Colors.white);
      for (var i = 0; i < 4; i++) {
        final p = Offset(x0 + (0.55 + (i % 2) * 0.9) * c, (_yardTop + 0.9 + (i ~/ 2) * 0.9) * c);
        canvas.drawCircle(p, c * 0.34, Paint()..color = Colors.black.withValues(alpha: 0.25));
      }
    }
    // Felder
    for (var n = 0; n < b.xy.length; n++) {
      final isConnector = b.xy[n].$2.isOdd;
      final r = c * (isConnector ? 0.27 : 0.36);
      var fill = const Color(0xFFFFF6DF);
      for (var s = 0; s < 4; s++) {
        if (b.start[s] == n) fill = active.contains(s) ? _seatColors[s] : Colors.grey;
      }
      if (n == b.goal) {
        canvas.drawCircle(ctr(n), c * 0.5, Paint()..color = const Color(0xFFFFD54F));
        canvas.drawCircle(ctr(n), c * 0.5, Paint()..style = PaintingStyle.stroke..strokeWidth = 2.5..color = Colors.black54);
        _star(canvas, ctr(n), c * 0.3);
        continue;
      }
      canvas.drawCircle(ctr(n), r, Paint()..color = fill);
      canvas.drawCircle(ctr(n), r, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.5..color = Colors.black54);
    }
  }

  void _star(Canvas canvas, Offset center, double radius) {
    final star = Path();
    for (var i = 0; i < 10; i++) {
      final r = i.isEven ? radius : radius * 0.45;
      final a = -pi / 2 + i * pi / 5;
      final p = Offset(center.dx + cos(a) * r, center.dy + sin(a) * r);
      i == 0 ? star.moveTo(p.dx, p.dy) : star.lineTo(p.dx, p.dy);
    }
    star.close();
    canvas.drawPath(star, Paint()..color = const Color(0xFFE65100));
  }

  @override
  bool shouldRepaint(_BoardPainter old) => old.active.length != active.length || old.turn != turn || old.over != over || old.skin != skin;
}
