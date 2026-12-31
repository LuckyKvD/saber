import 'dart:async';
import 'dart:math';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/games/pyro_audio.dart';
import 'package:saber/data/games/tiefenlicht/tl_config.dart';
import 'package:saber/data/games/tiefenlicht/tl_game.dart';
import 'package:saber/data/games/tiefenlicht/tl_level.dart';
import 'package:saber/data/games/tiefenlicht/tl_rumble.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/tiefenlicht/tl_painter.dart';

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

  final _input = TlInput();
  final _keys = <LogicalKeyboardKey>{};
  final _focus = FocusNode();
  var _axes = List<double>.filled(8, 0);

  /// Schwebender Stick: Ausgangspunkt und Ausschlag.
  Offset? _touchFrom;
  var _touch = Offset.zero;
  var _touchReel = 0.0;
  var _touchFire = false, _touchBomb = false;

  /// Kurze Meldung oben, mit der Spielzeit, bis zu der sie steht.
  String? _toast;
  var _toastUntil = 0.0;

  static const _sounds = {'shoot': ('tl_shot', 0.35), 'drop': ('tl_bomb', 0.6), 'bomb': ('tl_bang', 0.9), 'kill': ('tl_bang', 0.6), 'destroyed': ('tl_bang', 1.0), 'crash': ('tl_bang', 1.0), 'hurt': ('tl_hurt', 0.9), 'hit': ('tl_hurt', 0.8), 'enemyshot': ('tl_shot', 0.2), 'rescue': ('tl_rescue', 0.8), 'delivered': ('tl_rescue', 1.0), 'won': ('tl_rescue', 1.0)};
  static const _game2 = MethodChannel('de.luckykvd.feder/gamesound');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _stick.setMethodCallHandler(_onAxes);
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
    final level = widget.level ?? TlLevel.parse('Moosgrotte', await rootBundle.loadString('assets/tiefenlicht/level1.txt'));
    if (!mounted) return;
    setState(() {
      _game = TlGame(level);
      _scene = TlScene(level);
    });
  }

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
    setState(() {
      _paused = true;
      _pauseReason = reason;
      _choice = 0;
    });
  }

  void _resume() => setState(() {
    _paused = false;
    _map = false;
  });

  void _restart() => setState(() {
    final level = _game!.level;
    _game = TlGame(level);
    _scene = TlScene(level);
    _started = true;
    _paused = false;
    _map = false;
  });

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
  bool get _menu => !_started || _paused || _ended;

  List<(String, String, VoidCallback)> get _entries => [
    if (!_started) ('start', 'Losfliegen', () => setState(() => _started = true)),
    if (_paused) ('resume', 'Weiter', _resume),
    if (_paused || _ended) ('restart', 'Neu anfangen', _restart),
    ('settings', 'Einstellungen', () => unawaited(_settings())),
    ('leave', 'Verlassen', () => unawaited(Navigator.of(context).maybePop())),
  ];

  void _move(int by) {
    if (!_menu) return;
    setState(() => _choice = (_choice + by) % _entries.length);
  }

  static final _left2 = [LogicalKeyboardKey.gameButtonLeft2, LogicalKeyboardKey.keyQ];
  static final _right2 = [LogicalKeyboardKey.gameButtonRight2, LogicalKeyboardKey.keyE];

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final k = event.logicalKey;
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
      if (start && _paused) _resume();
      return KeyEventResult.handled;
    }
    if (start) _pause();
    if (k == LogicalKeyboardKey.gameButtonB || k == LogicalKeyboardKey.space) _game?.winch();
    if (k == LogicalKeyboardKey.keyL) _game?.toggleLight();
    if (k == LogicalKeyboardKey.gameButtonY || k == LogicalKeyboardKey.keyM) setState(() => _map = !_map);
    return KeyEventResult.handled;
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

    final swap = stows.tlSwapSticks.value;
    var (x, y) = stick(swap ? 2 : 0);
    final (ax, ay) = stick(swap ? 0 : 2);
    x += _axes[6] + (held(LogicalKeyboardKey.arrowRight) ? 1 : 0) - (held(LogicalKeyboardKey.arrowLeft) ? 1 : 0) + _touch.dx;
    y += _axes[7] + (held(LogicalKeyboardKey.arrowDown) ? 1 : 0) - (held(LogicalKeyboardKey.arrowUp) ? 1 : 0) + _touch.dy;
    _input
      ..fire = _touchFire || held(LogicalKeyboardKey.gameButtonA) || held(LogicalKeyboardKey.keyF)
      ..bomb = _touchBomb || held(LogicalKeyboardKey.gameButtonX) || held(LogicalKeyboardKey.keyG)
      ..x = x.clamp(-1, 1)
      ..y = y.clamp(-1, 1)
      ..aimX = ax
      ..aimY = ay
      ..reel = ((_right2.any(held) || _axes[5] > 0.3 ? 1 : 0) - (_left2.any(held) || _axes[4] > 0.3 ? 1 : 0) + _touchReel).clamp(-1, 1).toDouble();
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
        if (_sounds[e] case (final name, final volume) when stows.tlSound.value) unawaited(_send(_game2, 'play', {'name': name, 'volume': volume}));
        final note = switch (e) {
          'nothing' => 'Nichts in Reichweite – näher heran, bis ein weißer Ring erscheint',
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
          case 'wall':
            scene.burst(game.x, game.y, const Color(0xFFB9A48C), 6, 90);
          case 'hit':
            scene.burst(game.x, game.y, const Color(0xFFB9A48C), 16, 160);
            scene.shake = 0.6;
          case 'crash' || 'destroyed':
            scene.shake = 1;
          case 'bomb' || 'hurt':
            scene.shake = 0.4;
          case 'lantern':
            scene.burst(game.x, game.y, const Color(0xFFFFE08A), 40, 140);
          case 'broken':
            scene.burst(game.x, game.y + 30, const Color(0xFFFF7A2A), 24, 150);
          case 'secret':
            scene.burst(game.x, game.y, const Color(0xFFE5D4FF), 30, 110);
          case 'won':
            _choice = 0;
        }
      }
      if (_map) _choice = 0;
    }
    if (!_paused) scene.update(game, dt, _view.width, _view.height);
    setState(() {});
  }

  Future<void> _settings() async {
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: false,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, set) {
          Widget toggle(String key, String label, bool value, ValueChanged<bool> on) => SwitchListTile(key: Key(key), title: Text(label), value: value, onChanged: (v) => set(() => on(v)));
          Widget slider(String label, double value, double from, double to, ValueChanged<double> on) =>
              ListTile(title: Text(label), subtitle: Slider(value: value.clamp(from, to), min: from, max: to, onChanged: (v) => set(() => on(v))));
          return SafeArea(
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
                            label: Text(label),
                            selected: stows.tlRumble.value == i,
                            onSelected: (_) {
                              set(() => stows.tlRumble.value = i);
                              unawaited(TlRumble.play('grab'));
                            },
                          ),
                      ],
                    ),
                  ),
                  toggle('tl-device-rumble', 'Ohne Controller das Gerät vibrieren lassen', stows.tlDeviceRumble.value, (v) => stows.tlDeviceRumble.value = v),
                  ListTile(title: const Text('Rüttler testen'), trailing: const Icon(Icons.vibration), onTap: () => unawaited(TlRumble.play('crash'))),
                  toggle('tl-sound', 'Geräusche', stows.tlSound.value, (v) => stows.tlSound.value = v),
                  toggle('tl-shake', 'Bildschirmwackeln', stows.tlShake.value, (v) => stows.tlShake.value = v),
                  toggle('tl-swap', 'Linken und rechten Stick tauschen', stows.tlSwapSticks.value, (v) => stows.tlSwapSticks.value = v),
                  slider('Totzone der Sticks', stows.tlDeadZone.value, 0.05, 0.4, (v) => stows.tlDeadZone.value = v),
                  toggle('tl-left', 'Touch für Linkshänder', stows.tlLeftHanded.value, (v) => stows.tlLeftHanded.value = v),
                  slider('Größe der Touch-Knöpfe', stows.tlPadSize.value, 0.7, 1.5, (v) => stows.tlPadSize.value = v),
                  slider('Deckkraft der Touch-Knöpfe', stows.tlPadAlpha.value, 0.2, 1, (v) => stows.tlPadAlpha.value = v),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (mounted) _focus.requestFocus();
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
    final status = game.plantDestroyed ? 'Flucht: ${game.escape.ceil()} s' : (game.shielded ? 'Anlage geschützt' : 'Anlage angreifbar!');
    final hint = switch (game) {
      _ when game.phase == TlPhase.crashed => 'Absturz',
      _ when game.time < _toastUntil => _toast,
      _ when game.time < 6 && !_menu => _padUsed ? 'A: Kanone · X: Bombe · B: Winde · Y: Karte' : 'Links fliegen, rechts schießen',
      _ when game.carried is TlPerson => 'Seil ganz einholen, dann steigt die Person ein',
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
                  children: [bar(Icons.shield_outlined, game.hull, const Color(0xFF7FD6A0)), const SizedBox(height: 4), bar(Icons.bolt, game.energy, const Color(0xFFFFD36B))],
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
    Widget button(String key, IconData icon, {VoidCallback? tap, ValueChanged<bool>? hold}) => Padding(
      padding: const EdgeInsets.all(5),
      child: Listener(
        key: Key('tl-$key'),
        onPointerDown: (_) {
          tap?.call();
          hold?.call(true);
        },
        onPointerUp: (_) => hold?.call(false),
        onPointerCancel: (_) => hold?.call(false),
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
                    Row(children: [button('reel-in', Icons.keyboard_arrow_up, hold: (on) => _touchReel = on ? -1 : 0), button('bomb', Icons.brightness_7, hold: (on) => _touchBomb = on), if (_game!.level.dark) button('light', Icons.flashlight_on_outlined, tap: _game!.toggleLight)]),
                    Row(children: [button('reel-out', Icons.keyboard_arrow_down, hold: (on) => _touchReel = on ? 1 : 0), button('winch', Icons.anchor, tap: _game!.winch), button('fire', Icons.local_fire_department, hold: (on) => _touchFire = on)]),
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

  Widget _menuCard(TlGame game) {
    final won = game.phase == TlPhase.won;
    final over = game.phase == TlPhase.over;
    final minutes = game.time ~/ 60, seconds = (game.time % 60).round().toString().padLeft(2, '0');
    return Center(
      child: Card(
        color: const Color(0xEE101C24),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(won ? 'Alle gerettet!' : (over ? 'Game Over' : (_paused ? 'Pause' : 'Tiefenlicht')), style: const TextStyle(color: Color(0xFFFFD36B), fontSize: 24, fontWeight: FontWeight.w800)),
                if (_pauseReason != null && _paused) Text(_pauseReason!, style: const TextStyle(color: Colors.white70)),
                if (won || over)
                  Text('${game.score} Punkte · $minutes:$seconds Minuten${game.secretFound ? ' · Geheimraum gefunden' : ''}', key: const Key('tl-result'), style: const TextStyle(color: Colors.white)),
                if (!_started)
                  const Text(
                    'Rette alle Verschütteten, spreng die Bohranlage in der Tiefe und flieh zur Basis.\nLanden oder Winde – im Wasser hilft nur die Winde.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white70),
                  ),
                const SizedBox(height: 12),
                for (final (i, e) in _entries.indexed)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: SizedBox(
                      width: 220,
                      child: i == _choice ? FilledButton(key: Key('tl-${e.$1}'), onPressed: e.$3, child: Text(e.$2)) : OutlinedButton(key: Key('tl-${e.$1}'), onPressed: e.$3, child: Text(e.$2)),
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
