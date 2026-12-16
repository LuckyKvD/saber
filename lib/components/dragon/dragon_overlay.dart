import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/dragon/dragon_brain.dart';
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
  };

  /// In Tests läuft der Drache nie (kein Dauer-Zeitgeber).
  static bool get _allowed => !kIsWeb && !Platform.environment.containsKey('FLUTTER_TEST');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    stows.dragon.addListener(_update);
    stows.dragonSize.addListener(_applySize);
    _applySize();
    DragonOverlay.summon.addListener(_summon);
    if (_allowed) unawaited(_loadImages());
    _update();
  }

  Future<void> _loadImages() async {
    try {
      for (final e in _assets.entries) {
        final data = await rootBundle.load(e.value);
        final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
        final frame = await codec.getNextFrame();
        if (!mounted) return;
        _images[e.key] = frame.image;
      }
    } catch (e) {
      DragonOverlay.status.value = 'Bilder nicht geladen: $e';
    }
    _setStatus();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
    _update();
  }

  /// Größe sofort übernehmen, wenn der Regler bewegt wird.
  void _applySize() {
    _brain.unit = 14.0 * stows.dragonSize.value;
    _repaint.value++;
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
        : _images.length < _assets.length
        ? 'Lädt Bilder …'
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

  void _onTick(Timer _) {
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
      ],
    );
  }
}

/// Zeichnet den Drachen aus den Bildbögen (je 3 mal 2 Bilder, Zelle 300 mal 254 Pixel).
/// Die Bilder schauen nach links; für „rechts“ werden sie gespiegelt.
class DragonPainter extends CustomPainter {
  DragonPainter(this.brain, this.images, Listenable repaint) : super(repaint: repaint);

  final DragonBrain brain;
  final Map<DragonSheet, ui.Image> images;

  static const cellW = 300.0, cellH = 254.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (!brain.visible) return;
    final f = brain.frame;
    final img = images[f.sheet];
    if (img == null) return;
    final src = Rect.fromLTWH((f.frame % 3) * cellW, (f.frame ~/ 3) * cellH, cellW, cellH);
    final h = brain.height;
    final w = h * cellW / cellH;
    canvas.save();
    canvas.translate(brain.pos.dx, brain.pos.dy);
    if (brain.facing > 0) canvas.scale(-1, 1);
    canvas.drawImageRect(img, src, Rect.fromCenter(center: Offset.zero, width: w, height: h), Paint()..filterQuality = FilterQuality.medium);
    canvas.restore();
  }

  @override
  bool shouldRepaint(DragonPainter old) => false; // wird über [repaint] ausgelöst
}
