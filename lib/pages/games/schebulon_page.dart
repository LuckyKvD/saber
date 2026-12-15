import 'package:saber/components/theming/feder_context_menu.dart';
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
  return showDialog<NewSchebulon>(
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
  late Schebulon _g;
  late SavedGame _sg;
  late List<bool> _human;
  var _rolling = false;
  var _token = 0;
  var _disposed = false;
  var _endShown = false;
  int? _sel;

  bool get _humanTurn => _human[_g.turn];
  bool get _canRoll => !_g.over && !_rolling && _humanTurn && _g.canRoll;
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
      _g.choose(cat);
      _sel = null;
    });
    GameSound.play('piece', volume: 0.5);
    _save();
  }

  Future<void> _doRoll(int token) async {
    setState(() => _rolling = true);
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
    final wide = MediaQuery.sizeOf(context).width >= 760;
    final dice = _dicePanel(wide);
    final block = _block();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Schebulon'),
        actions: [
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
        child: wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 5, child: block),
                  Expanded(flex: 4, child: Center(child: SingleChildScrollView(child: dice))),
                ],
              )
            : Column(
                children: [
                  dice,
                  Expanded(child: block),
                ],
              ),
      ),
    );
  }

  Widget _dicePanel(bool wide) {
    return LayoutBuilder(
      builder: (context, box) {
        final avail = box.maxWidth.isFinite ? box.maxWidth : 400.0;
        // 5 Würfel (je 1,1 x Größe) + 8 Abstand je Würfel + 20 Innenrand
        final size = min(wide ? 110.0 : 72.0, (avail - 70) / 5.5);
        final color = _seatColors[_g.turn.clamp(0, 3)];
        final sel = _sel;
        final canCommit = sel != null && _humanTurn && _g.rolled && !_rolling;
        return Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_status, key: const Key('sb-status'), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < 5; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: GestureDetector(
                        key: Key('sb-die-$i'),
                        onTap: () => _tapDie(i),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: size * 1.1,
                              height: size * 1.1,
                              child: Center(
                                child: Die3D(
                                  key: Key('sb-die-face-$i'),
                                  value: _g.dice[i],
                                  size: size,
                                  rolling: _rolling && !_g.held[i],
                                  color: color,
                                  ring: _canHold && !_g.held[i],
                                ),
                              ),
                            ),
                            SizedBox(width: size * 1.1, height: 16, child: FittedBox(fit: BoxFit.scaleDown, child: Text(_g.held[i] ? 'behalten' : '', style: const TextStyle(fontSize: 11)))),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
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
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _block() {
    final scheme = Theme.of(context).colorScheme;
    final n = _g.players;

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
            decoration: BoxDecoration(color: bg, border: Border(bottom: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)))),
            child: child,
          ),
        ),
      );
    }

    Widget row(String label, Widget Function(int p) at, {bool bold = false, Color? tint}) {
      return Row(
        children: [
          cell(Text(label, style: TextStyle(fontWeight: bold ? FontWeight.bold : FontWeight.normal), overflow: TextOverflow.ellipsis), flex: 2.4, align: Alignment.centerLeft, bg: tint),
          for (var p = 0; p < n; p++) cell(at(p), bg: p == _g.turn && !_g.over ? scheme.primaryContainer.withValues(alpha: 0.35) : tint),
        ],
      );
    }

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
                content = Text('$v', style: const TextStyle(fontWeight: FontWeight.bold));
              } else if (canPick) {
                content = Text('${_g.potential(c)}', style: TextStyle(color: selected ? scheme.onPrimary : scheme.outline));
              } else {
                content = const Text('');
              }
              return cell(
                content,
                key: canPick ? Key('sb-cell-$c') : null,
                onTap: canPick ? () => setState(() => _sel = c) : null,
                bg: selected ? scheme.primary : (mine ? scheme.primaryContainer.withValues(alpha: 0.35) : null),
              );
            }(),
        ],
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(8),
      child: Column(
        children: [
          Row(
            children: [
              cell(const Text(''), flex: 2.4),
              for (var p = 0; p < n; p++)
                cell(
                  FittedBox(fit: BoxFit.scaleDown, child: Text(_g.names[p], style: TextStyle(fontWeight: FontWeight.bold, color: _seatColors[p]))),
                  bg: p == _g.turn && !_g.over ? scheme.primaryContainer.withValues(alpha: 0.35) : null,
                ),
            ],
          ),
          for (var c = 0; c < 6; c++) catRow(c),
          row('Zwischensumme', (p) => Text('${_g.upper(p)}'), tint: scheme.surfaceContainerHighest.withValues(alpha: 0.5)),
          row('Bonus (ab 63)', (p) => Text(_g.bonus(p) > 0 ? '+${_g.bonus(p)}' : '–'), tint: scheme.surfaceContainerHighest.withValues(alpha: 0.5)),
          for (var c = 6; c < 13; c++) catRow(c),
          row('Summe', (p) => Text('${_g.total(p)}', key: Key('sb-total-$p'), style: const TextStyle(fontWeight: FontWeight.bold)), bold: true, tint: scheme.surfaceContainerHighest),
        ],
      ),
    );
  }
}
