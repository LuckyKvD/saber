import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/dragon/dragon_brain.dart';
import 'package:saber/data/editor_activity.dart';
import 'package:saber/data/animation_packs.dart';
import 'package:saber/data/kino/kino_player_service.dart';
import 'package:saber/data/prefs.dart';

/// Legt den kleinen Drachen über die ganze App. Er fängt keine Berührungen ab. Er läuft nur,
/// solange Feder im Vordergrund ist, und zeichnet nur ca. 15-mal pro Sekunde und nur,
/// wenn er im Bild ist. Während er kurz „weg“ ist, läuft nur ein Zeitgeber.
class DragonOverlay extends StatefulWidget {
  const DragonOverlay({super.key, required this.child});

  final Widget child;

  /// Zählt hoch, wenn der Drache sofort kommen soll (Knopf in den Einstellungen).
  static final summon = ValueNotifier<int>(0);

  /// Kurzer Zustandstext für die Einstellungen (Fehlersuche).
  static final status = ValueNotifier<String>('noch nicht gestartet');

  @override
  State<DragonOverlay> createState() => _DragonOverlayState();
}

class _DragonOverlayState extends State<DragonOverlay> with WidgetsBindingObserver {
  final _brain = DragonBrain();
  final _repaint = ValueNotifier<int>(0);
  final _images = <DragonSheet, ui.Image>{};
  Timer? _timer;
  var _resumed = true;
  var _last = DateTime.now();

  static const _tick = Duration(milliseconds: 66);
  static const _assets = {
    DragonSheet.walk: 'assets/dragon/gehen.png',
    DragonSheet.look: 'assets/dragon/blick.png',
    DragonSheet.fire: 'assets/dragon/feuer.png',
    DragonSheet.flee: 'assets/dragon/flucht.png',
    DragonSheet.yawn: 'assets/dragon/gaehnen.png',
    DragonSheet.sleep: 'assets/dragon/schlafen.png',
    DragonSheet.pause: 'assets/dragon/pause.png',
    DragonSheet.hopp: 'assets/dragon/hopp.png',
    DragonSheet.drink: 'assets/dragon/trink.png',
  };

  /// In Tests läuft der Drache nie (kein Dauer-Zeitgeber).
  static bool get _allowed => !kIsWeb && !Platform.environment.containsKey('FLUTTER_TEST');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    stows.dragon.addListener(_update);
    stows.dragonSize.addListener(_applySize);
    stows.dragonSigns.addListener(_applySize);
    stows.dragonFigure.addListener(_figureChanged);
    AnimationPacks.instance.addListener(_figureChanged);
    _applySize();
    DragonOverlay.summon.addListener(_summon);
    if (_allowed) unawaited(_loadImages());
    _update();
  }

  var _loadGen = 0;
  var _loading = true;

  /// Lädt die Bögen der gewählten Figur (0 = eingebauter Drache, 1 bis 4 = zugeladenes Paket).
  /// Nur die aktive Figur liegt im Speicher; Bögen werden auf höchstens [_maxSheetWidth] Pixel Breite verkleinert.
  Future<void> _loadImages() async {
    final gen = ++_loadGen;
    _loading = true;
    final loaded = <DragonSheet, ui.Image>{};
    var slot = stows.dragonFigure.value;
    try {
      await AnimationPacks.instance.load();
      var pack = slot == 0 ? null : AnimationPacks.instance.pack(slot);
      if (pack == null) slot = 0;
      if (pack == null) {
        for (final e in _assets.entries) {
          final data = await rootBundle.load(e.value);
          loaded[e.key] = await _decode(data.buffer.asUint8List());
          if (gen != _loadGen || !mounted) return _drop(loaded);
        }
        _brain
          ..sheets = {...DragonBrain.defaultSheets}
          ..baseFacesLeft = true
          ..bob = false;
      } else {
        for (final sheet in pack.sheets) {
          final bytes = await AnimationPacks.instance.readSheet(slot, sheet);
          if (bytes == null || bytes.isEmpty) continue;
          try {
            loaded[sheet] = await _decode(bytes);
          } catch (_) {
            // Dieser Bogen ist kein lesbares Bild: überspringen.
          }
          if (gen != _loadGen || !mounted) return _drop(loaded);
        }
        if (!loaded.containsKey(DragonSheet.walk)) throw 'Bogen „gehen“ nicht lesbar';
        _brain
          ..sheets = {...loaded.keys}
          ..baseFacesLeft = pack.facesLeft
          ..bob = pack.bob;
      }
      final w = loaded[DragonSheet.walk]!;
      _brain.aspect = (w.width / 3) / (w.height / 2);
      for (final i in _images.values) {
        i.dispose();
      }
      _images
        ..clear()
        ..addAll(loaded);
      _repaint.value++;
    } catch (e) {
      _drop(loaded);
      DragonOverlay.status.value = 'Bilder nicht geladen: $e';
    }
    _loading = false;
    _setStatus();
  }

  static const _maxSheetWidth = 1260;

  Future<ui.Image> _decode(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    var frame = await codec.getNextFrame();
    if (frame.image.width > _maxSheetWidth) {
      final big = frame.image;
      final th = (big.height * _maxSheetWidth / big.width).round();
      big.dispose();
      final c2 = await ui.instantiateImageCodec(bytes, targetWidth: _maxSheetWidth, targetHeight: th);
      frame = await c2.getNextFrame();
    }
    return frame.image;
  }

  void _drop(Map<DragonSheet, ui.Image> m) {
    for (final i in m.values) {
      i.dispose();
    }
  }

  void _figureChanged() {
    if (_allowed) unawaited(_loadImages());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
    _update();
  }

  /// Größe sofort übernehmen, wenn der Regler bewegt wird.
  void _applySize() {
    _brain.unit = 14.0 * stows.dragonSize.value;
    _brain.signsEnabled = stows.dragonSigns.value;
    _repaint.value++;
  }

  /// Der Nutzer tippt auf den Drachen.
  void _touch() {
    _brain.touch();
    _repaint.value++;
    _setStatus();
  }

  void _summon() {
    _brain.summon();
    _setStatus();
  }

  void _setStatus() {
    final b = _brain;
    if (DragonOverlay.status.value.startsWith('Bilder nicht')) return;
    DragonOverlay.status.value = !_allowed
        ? 'Aus (Testumgebung)'
        : !stows.dragon.value
        ? 'Ausgeschaltet'
        : _loading
        ? 'Lädt Bilder …'
        : _watching
        ? 'Ausgeblendet (Film oder Notiz offen)'
        : !_resumed
        ? 'Pausiert (Feder nicht im Vordergrund)'
        : _timer == null
        ? 'Zeitgeber läuft nicht'
        : b.visible
        ? 'Im Bild (${b.phase.name})'
        : 'Gleich wieder da (noch ${b.waitLeft.ceil()} s)';
  }

  void _update() {
    final run = _allowed && _resumed && stows.dragon.value;
    if (run && _timer == null) {
      _last = DateTime.now();
      _timer = Timer.periodic(_tick, _onTick);
    } else if (!run) {
      _timer?.cancel();
      _timer = null;
      if (!stows.dragon.value) _brain.phase = DragonPhase.away;
      _repaint.value++;
    }
    _setStatus();
  }

  /// Läuft gerade ein Film oder Live-TV im Vollbild (oder im System-Bild-in-Bild), ist der Drache
  /// ausgeblendet. Im kleinen Mini-Fenster darf er bleiben.
  bool get _watching {
    // Beim Schreiben in einer Notiz bleibt die Figur weg.
    if (EditorActivity.writing) return true;
    final k = KinoPlayerService.instance;
    return k.active && (!k.mini || k.inPip);
  }

  void _onTick(Timer _) {
    if (_watching) {
      if (_brain.visible) {
        _brain
          ..phase = DragonPhase.away
          ..sign = null
          ..waitLeft = 3
          ..pos = const Offset(-1000, -1000);
        _repaint.value++;
      }
      _setStatus();
      return;
    }
    final now = DateTime.now();
    final dt = (now.difference(_last).inMicroseconds / 1e6).clamp(0.0, 0.25);
    _last = now;
    final wasVisible = _brain.visible;
    _brain.step(dt);
    // Nur zeichnen, wenn der Drache zu sehen ist (oder gerade verschwunden ist).
    if (_brain.visible || wasVisible) _repaint.value++;
    _setStatus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    stows.dragon.removeListener(_update);
    stows.dragonSize.removeListener(_applySize);
    stows.dragonSigns.removeListener(_applySize);
    stows.dragonFigure.removeListener(_figureChanged);
    AnimationPacks.instance.removeListener(_figureChanged);
    DragonOverlay.summon.removeListener(_summon);
    _timer?.cancel();
    _repaint.dispose();
    for (final i in _images.values) {
      i.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      textDirection: TextDirection.ltr,
      children: [
        Positioned.fill(child: widget.child),
        if (_allowed)
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: LayoutBuilder(
                  builder: (context, c) {
                    _brain.area = Size(c.maxWidth, c.maxHeight);
                    return CustomPaint(painter: DragonPainter(_brain, _images, _repaint), size: Size.infinite);
                  },
                ),
              ),
            ),
          ),
        if (_allowed) Positioned.fill(child: _DragonTouch(brain: _brain, onTouch: _touch)),
      ],
    );
  }
}

/// Fängt Berührungen nur auf der Fläche des Drachen ab; überall sonst gehen sie
/// ungehindert an die App darunter.
class _DragonTouch extends LeafRenderObjectWidget {
  const _DragonTouch({required this.brain, required this.onTouch});

  final DragonBrain brain;
  final VoidCallback onTouch;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderDragonTouch(brain, onTouch);

  @override
  void updateRenderObject(BuildContext context, _RenderDragonTouch renderObject) {
    renderObject
      ..brain = brain
      ..onTouch = onTouch;
  }
}

class _RenderDragonTouch extends RenderBox {
  _RenderDragonTouch(this.brain, this.onTouch);

  DragonBrain brain;
  VoidCallback onTouch;

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!brain.visible || !brain.touchRect.contains(position)) return false;
    result.add(BoxHitTestEntry(this, position));
    return true;
  }

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (event is PointerDownEvent) onTouch();
  }
}

/// Zeichnet den Drachen aus den Bildbögen (je 3 mal 2 Bilder).
/// Die Bilder schauen nach links; für „rechts“ werden sie gespiegelt.
class DragonPainter extends CustomPainter {
  DragonPainter(this.brain, this.images, Listenable repaint) : super(repaint: repaint);

  final DragonBrain brain;
  final Map<DragonSheet, ui.Image> images;

  @override
  void paint(Canvas canvas, Size size) {
    if (!brain.visible) return;
    final f = brain.frame;
    final img = images[f.sheet];
    if (img == null) return;
    final cellW = img.width / 3, cellH = img.height / 2;
    final src = Rect.fromLTWH((f.frame % 3) * cellW, (f.frame ~/ 3) * cellH, cellW, cellH);
    final r = brain.drawRect;
    canvas.save();
    if (brain.flips && (brain.facing > 0) == brain.baseFacesLeft) {
      canvas.translate(r.center.dx, 0);
      canvas.scale(-1, 1);
      canvas.translate(-r.center.dx, 0);
    }
    canvas.drawImageRect(img, src, r, Paint()..filterQuality = FilterQuality.medium);
    canvas.restore();
  }

  @override
  bool shouldRepaint(DragonPainter old) => false; // wird über [repaint] ausgelöst
}
