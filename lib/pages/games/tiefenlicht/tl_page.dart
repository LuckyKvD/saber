import 'dart:async';
import 'dart:math';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/games/game_awards.dart';
import 'package:saber/data/games/game_stats.dart';
import 'package:saber/data/games/game_trophies.dart';
import 'package:saber/data/games/pyro_audio.dart';
import 'package:saber/data/games/tiefenlicht/tl_campaign.dart';
import 'package:saber/data/games/tiefenlicht/tl_config.dart';
import 'package:saber/data/games/tiefenlicht/tl_game.dart';
import 'package:saber/data/games/tiefenlicht/tl_level.dart';
import 'package:saber/data/games/tiefenlicht/tl_rumble.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/tiefenlicht/tl_painter.dart';

enum _Screen { main, levels, slots, store, overwrite, best, trophies }

class TiefenlichtPage extends StatefulWidget {
  const TiefenlichtPage({super.key, this.level});

  /// Für Tests; sonst wird die erste Karte geladen.
  final TlLevel? level;

  @override
  State<TiefenlichtPage> createState() => _TiefenlichtPageState();
}

class _TiefenlichtPageState extends State<TiefenlichtPage> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const _stick = MethodChannel('de.luckykvd.feder/stick');
  static const _screen = MethodChannel('de.luckykvd.feder/screen');

  TlGame? _game;
  TlScene? _scene;
  late final Ticker _ticker;
  Timer? _padCheck;
  Duration _last = Duration.zero;
  var _acc = 0.0;
  var _started = false, _paused = false, _map = false, _padUsed = false, _hadPad = false;
  var _choice = 0;
  String? _pauseReason;
  Orientation? _orientation;
  Size _view = const Size(640, TlConfig.viewHeight);

  /// Menüseite, gewählter Speicherplatz und was nach dem Speichern geschieht.
  var _sub = _Screen.main;
  var _slot = 1;
  var _quitAfter = false;

  /// Level (ab 0), Runde und Punkte der Reihe vor diesem Level.
  var _stage = 0, _round = 0, _carried = 0;
  var _loading = false, _counted = false;
  Map<String, GameAward> _awards = const {};
  final _chosen = GlobalKey();

  final _input = TlInput();
  final _keys = <LogicalKeyboardKey>{};
  final _focus = FocusNode();
  var _axes = List<double>.filled(8, 0);

  /// Schwebender Stick: Ausgangspunkt und Ausschlag.
  Offset? _touchFrom;
  var _touch = Offset.zero;
  var _touchFire = false, _touchBomb = false;

  /// Kurze Meldung oben, mit der Spielzeit, bis zu der sie steht.
  String? _toast;
  var _toastUntil = 0.0;

  static const _sounds = {'shoot': ('tl_shot', 0.35), 'drop': ('tl_bomb', 0.6), 'bomb': ('tl_bang', 0.9), 'kill': ('tl_bang', 0.6), 'break': ('tl_bang', 0.5), 'destroyed': ('tl_bang', 1.0), 'crash': ('tl_bang', 1.0), 'hurt': ('tl_hurt', 0.9), 'enemyshot': ('tl_shot', 0.2), 'rescue': ('tl_rescue', 0.8), 'delivered': ('tl_rescue', 1.0), 'won': ('tl_rescue', 1.0)};
  static const _powerSound = ('tl_rescue', 0.7);
  static const _game2 = MethodChannel('de.luckykvd.feder/gamesound');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _stick.setMethodCallHandler(_onAxes);
    HardwareKeyboard.instance.addHandler(_strayKey);
    unawaited(_send(_stick, 'keys', {'on': true}));
    unawaited(_send(_stick, 'capture', {'on': true}));
    unawaited(_send(_screen, 'keepOn', {'on': true}));
    _ticker = createTicker(_onTick)..start();
    _padCheck = Timer.periodic(const Duration(seconds: 1), (_) => unawaited(_checkPad()));
    unawaited(_load());
    for (final (name, _) in _sounds.values) {
      unawaited(_send(_game2, 'play', {'name': name, 'volume': 0.0}));
    }
  }

  Future<void> _load() async {
    final level = await _levelFor(0);
    if (!mounted) return;
    setState(() {
      _game = TlGame(level, difficulty: _difficulty);
      _scene = TlScene(level);
    });
    _focus.requestFocus();
  }

  Future<TlLevel> _levelFor(int stage) async => widget.level ?? TlLevel.parse(tlStages[stage].name, await rootBundle.loadString(tlAsset(stage)), dark: tlStages[stage].dark);

  /// Startet das Level [stage] und merkt den Anfang im automatischen Platz.
  Future<void> _begin(int stage, {int carried = 0, int round = 0, int? diff}) async {
    if (_loading) return;
    _loading = true;
    if (diff != null) stows.tlDiff.value = diff;
    try {
      final level = await _levelFor(stage);
      if (!mounted) return;
      setState(() {
        _stage = stage;
        _round = round;
        _carried = carried;
        _game = TlGame(level, difficulty: _difficulty, round: round);
        _scene = TlScene(level);
        _started = true;
        _paused = false;
        _map = false;
        _counted = false;
        _sub = _Screen.main;
        _choice = 0;
        _toast = '${stage + 1} · ${tlStages[stage].name}';
        _toastUntil = 3;
      });
      final stats = GameStats.parse(stows.gameStats.value);
      stats.tl.played++;
      stows.gameStats.value = stats.toJson();
      _current.write(0);
      _focus.requestFocus();
    } finally {
      _loading = false;
    }
  }

  /// Der Stand am Anfang dieses Levels.
  TlSave get _current => TlSave(stage: _stage, score: _carried, diff: _difficulty.index, round: _round);

  /// Der Stand nach dem gewonnenen Level.
  TlSave get _next {
    final last = _stage == tlStages.length - 1;
    return TlSave(stage: last ? 0 : _stage + 1, score: _carried + _game!.score, diff: _difficulty.index, round: last ? _round + 1 : _round, seconds: _game!.time.round());
  }

  void _continueWith(TlSave s) => unawaited(_begin(s.stage, carried: s.score, round: s.round, diff: s.diff));

  void _go(_Screen screen) => setState(() {
    _sub = screen;
    _choice = 0;
    if (screen == _Screen.trophies) {
      unawaited(GameAwards.all().then((a) => mounted ? setState(() => _awards = a) : null));
    }
  });

  /// Bestwerte und Pokale festhalten, einmal je gewonnenem Level.
  void _record(TlGame g) {
    if (_counted) return;
    _counted = true;
    final last = _stage == tlStages.length - 1;
    final stats = GameStats.parse(stows.gameStats.value)
      ..tlDone(
        level: _stage + 1,
        score: g.score,
        seconds: g.time.round(),
        rescued: g.saved,
        ghosts: g.ghostKills,
        feats: {
          if (!g.lostLife) 'noloss',
          if (!g.usedCannon) 'bombs',
          if (g.lastDrop) 'lastdrop',
          if (last && g.level.boss) 'boss',
          if (last && g.level.boss && g.difficulty == TlDifficulty.hard) 'hard',
        },
      );
    stows.gameStats.value = stats.toJson();
    // Der Fortschritt bleibt auch ohne eigenen Speicherplatz erhalten.
    _next.write(0);
  }

  void _store(int slot, {bool sure = false}) {
    final old = TlSave.read(slot);
    final next = _next;
    if (!sure && old != null && (old.stage != next.stage || old.score != next.score)) {
      _slot = slot;
      _go(_Screen.overwrite);
      return;
    }
    next.write(slot);
    if (_quitAfter) {
      unawaited(Navigator.of(context).maybePop());
    } else {
      _continueWith(next);
    }
  }

  static TlDifficulty get _difficulty => TlDifficulty.values[stows.tlDiff.value.clamp(0, TlDifficulty.values.length - 1)];

  /// Nächste Stufe; vor dem Start gilt sie sofort, sonst beim Neuanfang.
  void _cycleDifficulty() => setState(() {
    stows.tlDiff.value = (_difficulty.index + 1) % TlDifficulty.values.length;
    if (!_started) _game = TlGame(_game!.level, difficulty: _difficulty);
  });

  String _describe(TlSave s) => 'Level ${s.stage + 1} · ${s.score} P · ${TlDifficulty.values[s.diff.clamp(0, 2)].label}${s.round > 0 ? ' · Runde ${s.round + 1}' : ''}';

  String _date(DateTime d) => '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

  static Future<void> _send(MethodChannel channel, String method, Map<String, Object?> args) async {
    try {
      await channel.invokeMethod<Object?>(method, args);
    } on MissingPluginException {
      // nur auf Android
    } on PlatformException {
      // ignorieren
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _padCheck?.cancel();
    _focus.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _stick.setMethodCallHandler(null);
    HardwareKeyboard.instance.removeHandler(_strayKey);
    unawaited(_send(_stick, 'keys', {'on': false}));
    unawaited(_send(_stick, 'capture', {'on': false}));
    unawaited(_send(_screen, 'keepOn', {'on': false}));
    unawaited(TlRumble.stop());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _pause();
  }

  Future<void> _checkPad() async {
    final pad = await PyroAudio.controllerPresent();
    if (!mounted) return;
    if (_hadPad && !pad) _pause('Controller getrennt');
    _hadPad = pad;
  }

  void _pause([String? reason]) {
    if (!_started || _paused || !mounted) return;
    unawaited(TlRumble.stop());
    if (!_ended) _current.write(0);
    setState(() {
      _sub = _Screen.main;
      _paused = true;
      _pauseReason = reason;
      _choice = 0;
    });
  }

  void _resume() => setState(() {
    _paused = false;
    _map = false;
  });

  /// Dasselbe Level noch einmal.
  void _restart() => unawaited(_begin(_stage, carried: _carried, round: _round));

  Future<Object?> _onAxes(MethodCall call) async {
    if (call.method != 'axes' || !mounted) return null;
    final old = _axes;
    _axes = [for (final v in call.arguments as List) (v as num).toDouble()];
    if (_axes.any((v) => v.abs() > 0.4)) _padUsed = true;
    // Steuerkreuz in Menüs.
    final dy = _axes[7];
    if (dy != 0 && old[7] == 0) _move(dy > 0 ? 1 : -1);
    return null;
  }

  bool get _ended => _game?.phase == TlPhase.won || _game?.phase == TlPhase.over;
  bool get _menu => !_started || _paused || _ended || _sub != _Screen.main;

  /// Zurück zur ersten Menüseite des Spiels.
  void _title() {
    unawaited(TlRumble.stop());
    setState(() {
      _started = false;
      _paused = false;
      _map = false;
      _sub = _Screen.main;
      _choice = 0;
      _game = TlGame(_game!.level, difficulty: _difficulty);
    });
  }

  List<(String, String, VoidCallback)> get _entries {
    final back = ('back', 'Zurück', () => _go(_Screen.main));
    final latest = TlSave.latest();
    switch (_sub) {
      case _Screen.levels:
        final open = TlSave.unlocked(GameStats.parse(stows.gameStats.value).tl.bestLevel);
        return [for (var i = 0; i <= open; i++) ('level$i', '${i + 1} · ${tlStages[i].name}', () => unawaited(_begin(i))), back];
      case _Screen.slots:
        return [
          for (var slot = 0; slot <= TlSave.slots; slot++)
            if (TlSave.read(slot) case final s?) ('slot$slot', '${TlSave.slotName(slot)} (${_date(s.updated!)})\n${_describe(s)}', () => _continueWith(s)),
          back,
        ];
      case _Screen.store:
        return [
          for (var slot = 1; slot <= TlSave.slots; slot++)
            ('store$slot', '${TlSave.slotName(slot)}: ${switch (TlSave.read(slot)) {
              null => 'leer',
              final s => _describe(s),
            }}', () => _store(slot)),
          back,
        ];
      case _Screen.overwrite:
        return [('overwrite', '${TlSave.slotName(_slot)} überschreiben', () => _store(_slot, sure: true)), ('back', 'Nicht überschreiben', () => _go(_Screen.store))];
      case _Screen.best || _Screen.trophies:
        return [back];
      case _Screen.main:
        break;
    }
    final diff = ('diff', 'Schwierigkeit: ${_difficulty.label}', _cycleDifficulty);
    final settings = ('settings', 'Einstellungen', () => unawaited(_settings()));
    final leave = ('leave', 'Verlassen', () => unawaited(Navigator.of(context).maybePop()));
    final title = ('title', 'Zum Hauptmenü', _title);
    if (!_started) {
      return [
        if (latest != null) ('continue', 'Fortsetzen: Level ${latest.stage + 1}', () => _continueWith(latest)),
        ('start', 'Neues Spiel', () => unawaited(_begin(0))),
        ('levels', 'Level wählen', () => _go(_Screen.levels)),
        if (latest != null) ('slots', 'Spielstände', () => _go(_Screen.slots)),
        ('best', 'Bestenliste', () => _go(_Screen.best)),
        ('trophies', 'Pokale', () => _go(_Screen.trophies)),
        diff,
        settings,
        leave,
      ];
    }
    if (_paused) return [('resume', 'Weiter', _resume), ('restart', 'Level neu anfangen', _restart), diff, settings, title, leave];
    if (_game?.phase == TlPhase.won) {
      return [
        ('save-next', 'Speichern und weiter', () {
          _quitAfter = false;
          _go(_Screen.store);
        }),
        ('save-quit', 'Speichern und beenden', () {
          _quitAfter = true;
          _go(_Screen.store);
        }),
        ('next', 'Weiter ohne Speichern', () => _continueWith(_next)),
        title,
        leave,
      ];
    }
    return [('restart', 'Noch einmal', _restart), diff, title, leave];
  }

  void _move(int by) {
    if (!_menu) return;
    setState(() => _choice = (_choice + by) % _entries.length);
    // Die Auswahl bleibt sichtbar, auch wenn die Liste länger als der Schirm ist.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final at = _chosen.currentContext;
      if (at != null) unawaited(Scrollable.ensureVisible(at, alignment: 0.5));
    });
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final k = event.logicalKey;
    // Lautstärke und Medientasten bleiben beim System.
    if (k.keyLabel.startsWith('Audio') || k.keyLabel.startsWith('Media')) return KeyEventResult.ignored;
    if (event is KeyUpEvent) {
      _keys.remove(k);
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent) return KeyEventResult.handled;
    // Zurück bleibt Zurück.
    if (k == LogicalKeyboardKey.goBack || k == LogicalKeyboardKey.escape) return KeyEventResult.ignored;
    _keys.add(k);
    if (k.keyLabel.startsWith('Game Button')) _padUsed = true;
    final ok = k == LogicalKeyboardKey.gameButtonA || k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.space;
    final start = k == LogicalKeyboardKey.gameButtonStart || k == LogicalKeyboardKey.keyP;
    if (_menu) {
      if (k == LogicalKeyboardKey.arrowUp) _move(-1);
      if (k == LogicalKeyboardKey.arrowDown) _move(1);
      if (ok) _entries[_choice.clamp(0, _entries.length - 1)].$3();
      if (k == LogicalKeyboardKey.gameButtonB && _sub != _Screen.main) {
        _go(_sub == _Screen.overwrite ? _Screen.store : _Screen.main);
      } else if ((start || k == LogicalKeyboardKey.gameButtonB) && _paused) {
        _resume();
      }
      return KeyEventResult.handled;
    }
    if (start) _pause();
    if (k == LogicalKeyboardKey.gameButtonY || k == LogicalKeyboardKey.keyM) setState(() => _map = !_map);
    return KeyEventResult.handled;
  }

  /// Fängt Controller-Tasten ab, wenn der Fokus (etwa im Startmenü) woanders liegt.
  bool _strayKey(KeyEvent event) {
    if (!mounted || _focus.hasFocus || !(ModalRoute.of(context)?.isCurrent ?? false)) return false;
    final handled = _onKey(_focus, event) == KeyEventResult.handled;
    if (handled) _focus.requestFocus();
    return handled;
  }

  void _readInput() {
    bool held(LogicalKeyboardKey k) => _keys.contains(k);
    final dead = stows.tlDeadZone.value;
    (double, double) stick(int at) {
      final x = _axes[at], y = _axes[at + 1];
      final m = sqrt(x * x + y * y);
      if (m <= dead) return (0, 0);
      final k = min(1.0, (m - dead) / (1 - dead)) / m;
      return (x * k, y * k);
    }

    var (x, y) = stick(stows.tlSwapSticks.value ? 2 : 0);
    x += _axes[6] + (held(LogicalKeyboardKey.arrowRight) ? 1 : 0) - (held(LogicalKeyboardKey.arrowLeft) ? 1 : 0) + _touch.dx;
    y += _axes[7] + (held(LogicalKeyboardKey.arrowDown) ? 1 : 0) - (held(LogicalKeyboardKey.arrowUp) ? 1 : 0) + _touch.dy;
    _input
      ..fire = _touchFire || held(LogicalKeyboardKey.gameButtonA) || held(LogicalKeyboardKey.keyF) || held(LogicalKeyboardKey.space)
      ..bomb = _touchBomb || held(LogicalKeyboardKey.gameButtonB) || held(LogicalKeyboardKey.gameButtonX) || held(LogicalKeyboardKey.keyG)
      ..x = x.clamp(-1, 1)
      ..y = y.clamp(-1, 1);
  }

  void _onTick(Duration now) {
    final dt = _last == Duration.zero ? 0.0 : min(0.05, (now - _last).inMicroseconds / 1e6);
    _last = now;
    final game = _game, scene = _scene;
    if (game == null || scene == null || dt == 0) return;
    if (!_menu) {
      _readInput();
      _acc += dt;
      while (_acc >= TlConfig.step) {
        game.step(_input);
        _acc -= TlConfig.step;
      }
      for (final blast in game.blasts) {
        scene.burst(blast.x, blast.y, const Color(0xFFFFA52F), 26, 190);
      }
      game.blasts.clear();
      final events = game.takeEvents();
      // Je Bild zählt ein Ereignis nur einmal.
      for (final e in events.toSet()) {
        unawaited(TlRumble.play(e));
        if ((e.startsWith('power') ? _powerSound : _sounds[e]) case (final name, final volume) when stows.tlSound.value) unawaited(_send(_game2, 'play', {'name': name, 'volume': volume}));
        final note = switch (e) {
          'refuel' => 'Tankstation: auftanken',
          'ghost' => 'Geisterhubschrauber!',
          'power0' => TlPowerKind.spread.label,
          'power1' => TlPowerKind.shield.label,
          'power2' => TlPowerKind.fuel.label,
          'power3' => TlPowerKind.life.label,
          'low' => 'Treibstoff knapp – zur Tankstation!',
          'shield' => 'Die Anlage ist geschützt: erst alle Verschütteten an Bord nehmen',
          'rescue' => 'An Bord!',
          'delivered' => 'In Sicherheit',
          'destroyed' => 'Anlage zerstört – zurück zur Basis!',
          _ => null,
        };
        if (note != null) {
          _toast = note;
          _toastUntil = game.time + 3;
        }
        switch (e) {
          case 'crash' || 'destroyed':
            scene.shake = 1;
          case 'bomb' || 'hurt' || 'break':
            scene.shake = 0.4;
          case 'won':
            _choice = 0;
            _record(game);
        }
      }
      if (_map) _choice = 0;
    }
    if (!_paused) scene.update(game, dt, _view.width, _view.height);
    setState(() {});
  }

  Future<void> _settings() async {
    // Im Blatt steuert Android das Steuerkreuz wieder selbst.
    unawaited(_send(_stick, 'capture', {'on': false}));
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: false,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, set) {
          Widget toggle(String key, String label, bool value, ValueChanged<bool> on) => SwitchListTile(key: Key(key), title: Text(label), value: value, onChanged: (v) => set(() => on(v)));
          Widget slider(String label, double value, double from, double to, ValueChanged<double> on) =>
              ListTile(title: Text(label), subtitle: Slider(value: value.clamp(from, to), min: from, max: to, onChanged: (v) => set(() => on(v))));
          return CallbackShortcuts(
            bindings: {const SingleActivator(LogicalKeyboardKey.gameButtonB): () => Navigator.of(context).pop()},
            child: SafeArea(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    title: const Text('Rüttler'),
                    subtitle: Wrap(
                      spacing: 6,
                      children: [
                        for (final (i, label) in const ['Aus', 'Schwach', 'Normal', 'Stark'].indexed)
                          ChoiceChip(
                            autofocus: i == 0,
                            label: Text(label),
                            selected: stows.tlRumble.value == i,
                            onSelected: (_) {
                              set(() => stows.tlRumble.value = i);
                              unawaited(TlRumble.play('bomb'));
                            },
                          ),
                      ],
                    ),
                  ),
                  toggle('tl-device-rumble', 'Ohne Controller das Gerät vibrieren lassen', stows.tlDeviceRumble.value, (v) => stows.tlDeviceRumble.value = v),
                  ListTile(title: const Text('Rüttler testen'), trailing: const Icon(Icons.vibration), onTap: () => unawaited(TlRumble.play('crash'))),
                  toggle('tl-sound', 'Geräusche', stows.tlSound.value, (v) => stows.tlSound.value = v),
                  toggle('tl-shake', 'Bildschirmwackeln', stows.tlShake.value, (v) => stows.tlShake.value = v),
                  toggle('tl-swap', 'Mit dem rechten Stick fliegen', stows.tlSwapSticks.value, (v) => stows.tlSwapSticks.value = v),
                  slider('Totzone der Sticks', stows.tlDeadZone.value, 0.05, 0.4, (v) => stows.tlDeadZone.value = v),
                  toggle('tl-left', 'Touch für Linkshänder', stows.tlLeftHanded.value, (v) => stows.tlLeftHanded.value = v),
                  slider('Größe der Touch-Knöpfe', stows.tlPadSize.value, 0.7, 1.5, (v) => stows.tlPadSize.value = v),
                  slider('Deckkraft der Touch-Knöpfe', stows.tlPadAlpha.value, 0.2, 1, (v) => stows.tlPadAlpha.value = v),
                ],
              ),
            ),
          ),
          );
        },
      ),
    );
    if (!mounted) return;
    unawaited(_send(_stick, 'capture', {'on': true}));
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final orientation = MediaQuery.orientationOf(context);
    if (_orientation != null && _orientation != orientation) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _pause('Gerät gedreht'));
    }
    _orientation = orientation;
    final game = _game, scene = _scene;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _onKey,
        child: game == null || scene == null
            ? const Center(child: CircularProgressIndicator())
            : LayoutBuilder(
                builder: (context, box) {
                  // Im Hochformat höchstens quadratisch, darunter bleibt Platz für die Daumen.
                  final height = min(box.maxHeight, box.maxWidth);
                  _view = Size(box.maxWidth / height * TlConfig.viewHeight, TlConfig.viewHeight);
                  return Stack(
                    children: [
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 0,
                        height: height,
                        child: CustomPaint(key: const Key('tl-field'), painter: TlPainter(game, scene, shakeOn: stows.tlShake.value, map: _map)),
                      ),
                      if (!_menu) Positioned.fill(child: _touchLayer(box.biggest)),
                      Positioned(left: 8, top: 8, right: 8, child: SafeArea(child: _hud(game))),
                      if (_menu) _menuCard(game),
                    ],
                  );
                },
              ),
      ),
    );
  }

  Widget _hud(TlGame game) {
    Widget bar(IconData icon, double value, Color color) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 4),
        SizedBox(width: 90, child: LinearProgressIndicator(value: value / 100, color: color, backgroundColor: Colors.white24, minHeight: 7)),
      ],
    );
    final target = game.level.boss ? 'Schlund' : 'Anlage';
    final status = game.plantDestroyed ? 'Flucht: ${game.escape.ceil()} s' : '$target ${game.shielded ? 'geschützt' : 'angreifbar!'}';
    final hint = switch (game) {
      _ when game.phase == TlPhase.crashed => 'Absturz',
      _ when game.time < _toastUntil => _toast,
      _ when game.time < 8 && !_menu => _padUsed ? 'A: Kanone · X oder B: Bombe · Y: Karte · Eingang freibomben' : 'Links fliegen, rechts schießen · Eingang freibomben',
      _ => null,
    };
    return Column(
      children: [
        DecoratedBox(
          decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(10)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [bar(Icons.shield_outlined, game.hull, const Color(0xFF7FD6A0)), const SizedBox(height: 4), bar(Icons.local_gas_station, game.fuel, const Color(0xFFFFD36B))],
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Gerettet ${game.saved}/${game.people.length} · an Bord ${game.aboard} · Leben ${game.lives}\n$status',
                    key: const Key('tl-progress'),
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ),
                if (!_menu) IconButton(key: const Key('tl-map'), color: Colors.white, icon: const Icon(Icons.map_outlined), onPressed: () => setState(() => _map = !_map)),
                if (!_menu) IconButton(key: const Key('tl-pause'), color: Colors.white, icon: const Icon(Icons.pause), onPressed: _pause),
              ],
            ),
          ),
        ),
        if (hint != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: DecoratedBox(
              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                child: Text(hint, style: const TextStyle(color: Colors.white, fontSize: 13)),
              ),
            ),
          ),
      ],
    );
  }

  /// Schwebender Stick auf einer Seite, Knöpfe auf der anderen; verschwindet, sobald ein Controller benutzt wird.
  Widget _touchLayer(Size size) {
    final left = stows.tlLeftHanded.value;
    final s = stows.tlPadSize.value;
    Widget button(String key, IconData icon, {required ValueChanged<bool> hold}) => Padding(
      padding: const EdgeInsets.all(5),
      child: Listener(
        key: Key('tl-$key'),
        onPointerDown: (_) => hold(true),
        onPointerUp: (_) => hold(false),
        onPointerCancel: (_) => hold(false),
        child: CircleAvatar(radius: 28 * s, backgroundColor: Colors.white24, child: Icon(icon, color: Colors.white, size: 26 * s)),
      ),
    );
    return Stack(
      children: [
        Positioned(
          left: left ? size.width / 2 : 0,
          right: left ? 0 : size.width / 2,
          top: 60,
          bottom: 0,
          child: GestureDetector(
            key: const Key('tl-stick'),
            behavior: HitTestBehavior.opaque,
            onPanDown: (d) => setState(() {
              _padUsed = false;
              _touchFrom = d.globalPosition;
              _touch = Offset.zero;
            }),
            onPanUpdate: (d) {
              final from = _touchFrom;
              if (from == null) return;
              var v = (d.globalPosition - from) / (60 * s);
              if (v.distance > 1) v = v / v.distance;
              _touch = v;
            },
            onPanEnd: (_) => _releaseStick(),
            onPanCancel: _releaseStick,
          ),
        ),
        if (!_padUsed) ...[
          if (_touchFrom case final from?)
            Positioned(
              left: from.dx - 60 * s,
              top: from.dy - 60 * s,
              child: IgnorePointer(
                child: Opacity(
                  opacity: stows.tlPadAlpha.value,
                  child: Container(
                    width: 120 * s,
                    height: 120 * s,
                    decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.white24),
                    alignment: Alignment(_touch.dx, _touch.dy),
                    child: CircleAvatar(radius: 22 * s, backgroundColor: Colors.white70),
                  ),
                ),
              ),
            ),
          Positioned(
            left: left ? 8 : null,
            right: left ? null : 8,
            bottom: 8,
            child: SafeArea(
              child: Opacity(
                opacity: stows.tlPadAlpha.value,
                child: Column(
                  children: [
                    Row(children: [button('bomb', Icons.brightness_7, hold: (on) => _touchBomb = on), button('fire', Icons.local_fire_department, hold: (on) => _touchFire = on)]),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  void _releaseStick() => setState(() {
    _touchFrom = null;
    _touch = Offset.zero;
  });

  String get _heading => switch (_sub) {
    _Screen.levels => 'Level wählen',
    _Screen.slots => 'Spielstände',
    _Screen.store => 'Wohin speichern?',
    _Screen.overwrite => 'Platz ist belegt',
    _Screen.best => 'Bestenliste',
    _Screen.trophies => 'Pokale',
    _Screen.main => switch (_game?.phase) {
      TlPhase.won => _stage == tlStages.length - 1 ? 'Der Schlund ist besiegt!' : 'Alle gerettet!',
      TlPhase.over => 'Game Over',
      _ => _paused ? 'Pause' : 'Tiefenlicht',
    },
  };

  /// Text über den Knöpfen: Ergebnis, Anleitung, Bestwerte oder Pokale.
  List<Widget> _menuText(TlGame game) {
    const soft = TextStyle(color: Colors.white70);
    const bright = TextStyle(color: Colors.white);
    final minutes = game.time ~/ 60, seconds = (game.time.floor() % 60).toString().padLeft(2, '0');
    switch (_sub) {
      case _Screen.best:
        final r = GameStats.parse(stows.gameStats.value).tl;
        return [
          if (r.levels.isEmpty) const Text('Noch kein Level geschafft.', style: soft),
          for (final level in r.levels.keys.toList()..sort())
            Text('$level · ${tlStages[(level - 1).clamp(0, tlStages.length - 1)].name}: ${r.levels[level]!.$1} P · ${r.levels[level]!.$2} s', style: bright),
          if (r.rescued > 0) Text('${r.rescued} Menschen gerettet', style: soft),
        ];
      case _Screen.trophies:
        return [
          for (final t in gameTrophies['Tiefenlicht']!)
            Text('${_awards.containsKey(t.trophy.id) ? '★' : '☆'} ${t.trophy.title}: ${t.how}', style: _awards.containsKey(t.trophy.id) ? bright : soft),
        ];
      case _Screen.overwrite:
        return [Text('Dort liegt: ${_describe(TlSave.read(_slot)!)}', style: bright)];
      case _Screen.main:
        return [
          if (_pauseReason != null && _paused) Text(_pauseReason!, style: soft),
          if (_ended)
            Text('Level ${_stage + 1}: ${game.score} Punkte · $minutes:$seconds Minuten\nGesamt: ${_carried + game.score} Punkte', key: const Key('tl-result'), textAlign: TextAlign.center, style: bright),
          if (!_started)
            const Text(
              'Bomb den Eingang frei, rette alle durch langsames Überfliegen, spreng die Anlage ganz unten und kehr zur Basis zurück.\nFels ist tödlich. Aufsetzen nur auf Tankstationen.',
              textAlign: TextAlign.center,
              style: soft,
            ),
        ];
      case _Screen.levels || _Screen.slots || _Screen.store:
        return const [];
    }
  }

  Widget _menuCard(TlGame game) {
    return Center(
      child: Card(
        color: const Color(0xEE101C24),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_heading, style: const TextStyle(color: Color(0xFFFFD36B), fontSize: 22, fontWeight: FontWeight.w800)),
                ..._menuText(game),
                const SizedBox(height: 8),
                for (final (i, e) in _entries.indexed)
                  Padding(
                    key: i == _choice ? _chosen : null,
                    padding: const EdgeInsets.only(top: 6),
                    child: SizedBox(
                      width: 250,
                      child: i == _choice
                          ? FilledButton(key: Key('tl-${e.$1}'), onPressed: e.$3, child: Text(e.$2, textAlign: TextAlign.center))
                          : OutlinedButton(key: Key('tl-${e.$1}'), onPressed: e.$3, child: Text(e.$2, textAlign: TextAlign.center)),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
