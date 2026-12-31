import 'dart:async';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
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
import 'package:saber/data/games/tiefenlicht/tl_music.dart';
import 'package:saber/data/nextcloud/saber_syncer.dart';
import 'package:saber/data/games/tiefenlicht/tl_rumble.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/pad_menu.dart';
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
  final _music = TlMusic();
  var _hidden = false, _bossMet = false;

  /// Cheats gelten bis zum nächsten Spiel ohne sie; so ein Flug zählt und speichert nicht.
  var _god = false, _weapons = false, _cheated = false, _sheetOpen = false;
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
    unawaited(_music.load());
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
  /// Welcher Titel gerade dran ist; der Endgegner behält seinen, sobald er einmal gesehen wurde.
  int get _track {
    final g = _game;
    if (g == null || !_started) return TlMusic.menu;
    if (g.phase == TlPhase.won) return TlMusic.victory;
    final at = g.level.plant;
    if (g.level.boss && at != null && (g.x - at.x).abs() < TlConfig.bossRange && (g.y - at.y).abs() < TlConfig.bossRange) _bossMet = true;
    return g.level.boss && _bossMet ? TlMusic.boss : TlMusic.level(_stage);
  }

  Future<void> _begin(int stage, {int carried = 0, int round = 0, int? diff, bool fresh = false}) async {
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
        if (fresh) _cheated = false;
        _cheated = _cheated || _god || _weapons;
        _game = TlGame(level, difficulty: _difficulty, round: round)
          ..god = _god
          ..allWeapons = _weapons;
        _scene = TlScene(level);
        _started = true;
        _paused = false;
        _map = false;
        _counted = false;
        _bossMet = false;
        _sub = _Screen.main;
        _choice = 0;
        _toast = '${stage + 1} · ${tlStages[stage].name}';
        _toastUntil = 3;
      });
      if (!_cheated) {
        final stats = GameStats.parse(stows.gameStats.value);
        stats.tl.played++;
        stows.gameStats.value = stats.toJson();
        _current.write(0);
      }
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

  void _continueWith(TlSave s, {bool fresh = false}) => unawaited(_begin(s.stage, carried: s.score, round: s.round, diff: s.diff, fresh: fresh));

  void _go(_Screen screen) => setState(() {
    _sub = screen;
    _choice = 0;
    if (screen == _Screen.trophies) {
      unawaited(GameAwards.all().then((a) => mounted ? setState(() => _awards = a) : null));
    }
  });

  /// Bestwerte und Pokale festhalten, einmal je gewonnenem Level.
  void _record(TlGame g) {
    if (_counted || _cheated) return;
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
    unawaited(_music.stop());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _hidden = state != AppLifecycleState.resumed;
    if (_hidden) {
      _pause();
      // Im Hintergrund zeichnet nichts mehr, also sofort anhalten.
      unawaited(_music.show(_track, paused: true));
    } else {
      // Ein Abgleich kann inzwischen Titel gebracht haben.
      unawaited(_music.load());
    }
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
    if (!_ended && !_cheated) _current.write(0);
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
    int dir(List<double> a) => a[7] != 0 ? (a[7] > 0 ? 1 : -1) : (a[1].abs() > 0.6 ? (a[1] > 0 ? 1 : -1) : 0);
    final dy = dir(_axes);
    if (dy != 0 && dir(old) == 0) _move(dy);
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
        return [for (var i = 0; i <= open; i++) ('level$i', '${i + 1} · ${tlStages[i].name}', () => unawaited(_begin(i, fresh: true))), back];
      case _Screen.slots:
        return [
          for (var slot = 0; slot <= TlSave.slots; slot++)
            if (TlSave.read(slot) case final s?) ('slot$slot', '${TlSave.slotName(slot)} (${_date(s.updated!)})\n${_describe(s)}', () => _continueWith(s, fresh: true)),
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
        if (latest != null) ('continue', 'Fortsetzen: Level ${latest.stage + 1}', () => _continueWith(latest, fresh: true)),
        ('start', 'Neues Spiel', () => unawaited(_begin(0, fresh: true))),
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
        if (!_cheated) ...[
        ('save-next', 'Speichern und weiter', () {
          _quitAfter = false;
          _go(_Screen.store);
        }),
        ('save-quit', 'Speichern und beenden', () {
          _quitAfter = true;
          _go(_Screen.store);
        }),
        ],
        ('next', _cheated ? 'Weiter (mit Cheats wird nicht gespeichert)' : 'Weiter ohne Speichern', () => _continueWith(_next)),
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
    if (cheatCombo(_keys)) {
      unawaited(_cheats());
      return KeyEventResult.handled;
    }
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
      } else if (k == LogicalKeyboardKey.gameButtonB && _ended) {
        _title();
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
      // Manche Geräte melden A als Bestätigen-Taste; außerdem zählt, was das System als gedrückt führt.
      ..fire = _touchFire || const [LogicalKeyboardKey.gameButtonA, LogicalKeyboardKey.keyF, LogicalKeyboardKey.space, LogicalKeyboardKey.enter, LogicalKeyboardKey.select, LogicalKeyboardKey.numpadEnter].any((k) => held(k) || HardwareKeyboard.instance.logicalKeysPressed.contains(k))
      ..bomb = _touchBomb || const [LogicalKeyboardKey.gameButtonB, LogicalKeyboardKey.gameButtonX, LogicalKeyboardKey.keyG].any((k) => held(k) || HardwareKeyboard.instance.logicalKeysPressed.contains(k))
      ..x = x.clamp(-1, 1)
      ..y = y.clamp(-1, 1);
  }

  void _onTick(Duration now) {
    final dt = _last == Duration.zero ? 0.0 : min(0.05, (now - _last).inMicroseconds / 1e6);
    _last = now;
    // Auch auf dem Titelbild, wo noch nichts simuliert wird.
    unawaited(_music.show(_track, paused: _hidden || (_started && _paused)));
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
          'power4' => TlPowerKind.ammo.label,
          'ammo' => 'Aufmunitioniert',
          'empty' => 'Keine Munition – zum Depot oder zur Basis',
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

  /// Ein Menüblatt, in dem der Controller alles bedient.
  Future<void> _sheet(String title, List<PadRow> Function() rows) async {
    if (_sheetOpen) return;
    _sheetOpen = true;
    _keys.clear();
    // Im Blatt steuert Android Steuerkreuz und Stick wieder selbst.
    unawaited(_send(_stick, 'capture', {'on': false}));
    await showPadSheet(context, title, rows);
    _sheetOpen = false;
    if (!mounted) return;
    _keys.clear();
    unawaited(_send(_stick, 'capture', {'on': true}));
    _focus.requestFocus();
  }

  Future<void> _settings() async {
    var choose = false, remove = false, sure = false;
    await _music.load();
    if (!mounted) return;
    String onOff(bool v) => v ? 'an' : 'aus';
    PadRow toggle(String id, String label, bool value, ValueChanged<bool> set) => PadRow(id, '$label: ${onOff(value)}', onStep: (_) => set(!value));
    PadRow scale(String id, String label, double value, double from, double to, double by, ValueChanged<double> set) =>
        PadRow(id, '$label: ${(value * 100).round()} %', onStep: (d) => set((value + d * by).clamp(from, to)), onSelect: () => set(value + by > to + 0.001 ? from : min(to, value + by)));
    const rumble = ['Aus', 'Schwach', 'Normal', 'Stark'];
    void leave(VoidCallback mark) {
      mark();
      Navigator.of(context).pop();
    }

    await _sheet('Einstellungen', () => [
      toggle('tl-music', 'Musik', stows.tlMusic.value, (v) => stows.tlMusic.value = v),
      scale('tl-music-vol', 'Lautstärke Musik', stows.tlMusicVol.value, 0, 1, 0.1, (v) {
        stows.tlMusicVol.value = v;
        unawaited(_music.settings());
      }),
      PadRow('tl-fade', 'Überblendung: ${stows.tlFade.value.toStringAsFixed(1)} s', onStep: (d) {
        stows.tlFade.value = (stows.tlFade.value + d * 0.5).clamp(0.0, 5.0);
        unawaited(_music.settings());
      }, onSelect: () {
        stows.tlFade.value = stows.tlFade.value >= 5 ? 0 : stows.tlFade.value + 0.5;
        unawaited(_music.settings());
      }),
      PadRow('tl-music-pick', 'Musik auswählen (${_music.have.length} von ${TlMusic.count} vorhanden)', onSelect: () => leave(() => choose = true)),
      if (_music.have.isNotEmpty && _music.have.length < TlMusic.count)
        PadRow('tl-music-missing', 'Fehlt: ${[for (var n = 1; n <= TlMusic.count; n++) if (!_music.have.contains(n)) '$n (${TlMusic.slotName(n)})'].join(', ')}'),
      if (_music.have.isNotEmpty) PadRow('tl-music-sync', _musicSync()),
      if (_music.have.isNotEmpty)
        PadRow('tl-music-remove', sure ? 'Wirklich auf allen Geräten entfernen? Noch einmal A' : 'Musik entfernen', onSelect: () {
          if (sure) {
            leave(() => remove = true);
          } else {
            sure = true;
          }
        }),
      PadRow('tl-rumble', 'Rüttler: ${rumble[stows.tlRumble.value.clamp(0, 3)]}', onStep: (d) {
        stows.tlRumble.value = (stows.tlRumble.value + d) % rumble.length;
        unawaited(TlRumble.play('bomb'));
      }),
      toggle('tl-device-rumble', 'Ohne Controller das Gerät vibrieren lassen', stows.tlDeviceRumble.value, (v) => stows.tlDeviceRumble.value = v),
      PadRow('tl-rumble-test', 'Rüttler testen', onSelect: () => unawaited(TlRumble.play('crash'))),
      toggle('tl-sound', 'Geräusche', stows.tlSound.value, (v) => stows.tlSound.value = v),
      toggle('tl-shake', 'Bildschirmwackeln', stows.tlShake.value, (v) => stows.tlShake.value = v),
      toggle('tl-swap', 'Mit dem rechten Stick fliegen', stows.tlSwapSticks.value, (v) => stows.tlSwapSticks.value = v),
      scale('tl-dead', 'Totzone der Sticks', stows.tlDeadZone.value, 0.05, 0.4, 0.05, (v) => stows.tlDeadZone.value = v),
      toggle('tl-left', 'Touch für Linkshänder', stows.tlLeftHanded.value, (v) => stows.tlLeftHanded.value = v),
      scale('tl-size', 'Größe der Touch-Knöpfe', stows.tlPadSize.value, 0.7, 1.5, 0.1, (v) => stows.tlPadSize.value = v),
      scale('tl-alpha', 'Deckkraft der Touch-Knöpfe', stows.tlPadAlpha.value, 0.2, 1, 0.1, (v) => stows.tlPadAlpha.value = v),
    ]);
    if (!mounted) return;
    if (remove) {
      await _music.removeAll();
    } else if (choose) {
      await _chooseMusic();
    } else {
      return;
    }
    if (mounted) await _settings();
  }

  /// Stand des Abgleichs je Titel.
  String _musicSync() {
    if (!stows.loggedIn) return 'Abgleich: nicht angemeldet, Titel nur auf diesem Gerät';
    final waiting = {
      for (final f in [...syncer.uploader.pending, ...syncer.downloader.pending]) (f as SaberSyncFile).relativeLocalPath,
    };
    final broken = stows.fileSyncCorruptFiles.value;
    final open = <String>[], failed = <String>[];
    var done = 0;
    for (final n in _music.have.toList()..sort()) {
      final path = '${TlMusic.folder}/${TlMusic.fileOf(n)}';
      if (broken.contains(path)) {
        failed.add('$n');
      } else if (waiting.contains(path)) {
        open.add('$n');
      } else {
        done++;
      }
    }
    return ['Abgleich: $done abgeglichen', if (open.isNotEmpty) 'wartet: ${open.join(', ')}', if (failed.isNotEmpty) 'Fehler: ${failed.join(', ')}'].join(' · ');
  }

  /// Dateien wie „Titel 1 Tiefenlicht“ wählen; die Zahl bestimmt den Platz.
  Future<void> _chooseMusic() async {
    try {
      final picked = await FilePicker.pickFiles(type: FileType.any);
      if (picked == null || picked.isEmpty) return;
      final result = await _music.add([for (final f in picked) if (f.path != null) (f.name, f.path!)]);
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text('${result.added} Titel übernommen${result.skipped > 0 ? ', ${result.skipped} passen nicht (erwartet: „Titel 1“ bis „Titel 11“ im Namen)' : ''}.')),
      );
    } catch (_) {
      // Auswahl abgebrochen oder nicht lesbar.
    }
  }

  /// Beide Sticks gedrückt: unverletzlich, alle Waffen, Levelsprung.
  Future<void> _cheats() async {
    if (_sheetOpen || _game == null) return;
    final running = _started && !_paused && !_ended;
    if (running) _pause('Cheatmenü');
    var target = _stage;
    var jump = false;
    void apply() {
      if (_god || _weapons) _cheated = true;
      _game
        ?..god = _god
        ..allWeapons = _weapons;
    }

    await _sheet('Cheatmenü', () => [
      PadRow('cheat-god', 'Godmode (unverletzlich, alle Waffen): ${_god ? 'an' : 'aus'}', onStep: (_) {
        _god = !_god;
        apply();
      }),
      PadRow('cheat-weapons', 'Alle Waffen (Streuschuss, keine Munitionsgrenze): ${_weapons || _god ? 'an' : 'aus'}', onStep: (_) {
        _weapons = !_weapons;
        apply();
      }),
      PadRow('cheat-level', 'Zu Level ${target + 1}: ${tlStages[target].name}', onStep: (d) => target = (target + d) % tlStages.length, onSelect: () {
        jump = true;
        Navigator.of(context).pop();
      }),
    ]);
    if (!mounted) return;
    if (jump) {
      _cheated = true;
      await _begin(target, round: _round);
    } else if (running) {
      _resume();
    }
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
                    'Gerettet ${game.saved}/${game.people.length} · an Bord ${game.aboard} · Leben ${game.lives}\nSchuss ${game.endless ? '∞' : game.ammo} · Bomben ${game.endless ? '∞' : game.bombsLeft}${_cheated ? ' · CHEATS' : ''}\n$status',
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
              'Bomb den Eingang frei, rette alle durch langsames Überfliegen, spreng die Anlage ganz unten und kehr zur Basis zurück.\nFels ist tödlich. Aufsetzen nur auf Tankstationen. Munition gibt es an der Basis und an den grünen Depots.',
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
