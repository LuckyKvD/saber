import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/dragon/dragon_brain.dart';
import 'package:saber/data/prefs.dart';

/// Legt den kleinen Drachen über die ganze App. Er fängt keine Berührungen ab. Er läuft nur,
/// solange Feder im Vordergrund ist, und zeichnet nur ca. 15-mal pro Sekunde und nur,
/// wenn er im Bild ist. Während er „weg“ ist, läuft nur ein Zeitgeber.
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
  Timer? _timer;
  var _resumed = true;
  var _last = DateTime.now();

  static const _tick = Duration(milliseconds: 66);

  /// In Tests läuft der Drache nie (kein Dauer-Zeitgeber).
  static bool get _allowed => !kIsWeb && !Platform.environment.containsKey('FLUTTER_TEST');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    stows.dragon.addListener(_update);
    DragonOverlay.summon.addListener(_summon);
    _update();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
    _update();
  }

  void _summon() {
    _brain.summon();
    _setStatus();
  }

  void _setStatus() {
    final b = _brain;
    DragonOverlay.status.value = !_allowed
        ? 'Aus (Testumgebung)'
        : !stows.dragon.value
        ? 'Ausgeschaltet'
        : !_resumed
        ? 'Pausiert (Feder nicht im Vordergrund)'
        : _timer == null
        ? 'Zeitgeber läuft nicht'
        : b.visible
        ? 'Im Bild (${b.phase.name})'
        : 'Wartet auf den nächsten Auftritt (noch ${b.waitLeft.ceil()} s)';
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
    DragonOverlay.summon.removeListener(_summon);
    _timer?.cancel();
    _repaint.dispose();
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
                    _brain.unit = 11.0 * stows.dragonSize.value;
                    return CustomPaint(painter: DragonPainter(_brain, _repaint), size: Size.infinite);
                  },
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Zeichnet den Drachen aus Kreisen und wenigen Linien (kein Bild, kein Fremdwerk).
class DragonPainter extends CustomPainter {
  DragonPainter(this.brain, Listenable repaint) : super(repaint: repaint);

  final DragonBrain brain;

  static const _body = Color(0xFF2E9E6B);
  static const _belly = Color(0xFFB8E0A0);
  static const _spine = Color(0xFFE0A526);
  static const _wing = Color(0xFFC0392B);

  @override
  void paint(Canvas canvas, Size size) {
    if (!brain.visible && brain.sparks.isEmpty) return;
    final u = brain.unit;
    final pts = brain.bodyPoints();
    final f = brain.facing;

    // Flügelchen hinter dem Körper
    final wingBase = pts.length > 2 ? pts[2] : brain.head;
    final flap = math.sin(brain.clock * (brain.walking ? 14 : 4)) * 0.35;
    final wing = Path()
      ..moveTo(wingBase.dx, wingBase.dy - u * 0.3)
      ..quadraticBezierTo(wingBase.dx - f * u * 0.4, wingBase.dy - u * (1.6 + flap), wingBase.dx - f * u * 1.5, wingBase.dy - u * (1.1 + flap))
      ..quadraticBezierTo(wingBase.dx - f * u * 0.9, wingBase.dy - u * 0.7, wingBase.dx - f * u * 0.2, wingBase.dy);
    canvas.drawPath(wing, Paint()..color = _wing.withValues(alpha: 0.9));

    // Schwanz bis Kopf (hinten zuerst)
    for (var i = pts.length - 1; i >= 1; i--) {
      final t = i / (pts.length - 1);
      final r = u * (0.85 - 0.6 * t);
      canvas.drawCircle(pts[i], r, Paint()..color = _body);
      canvas.drawCircle(pts[i] + Offset(0, r * 0.35), r * 0.55, Paint()..color = _belly);
      if (i.isEven) {
        // Rückenzacke
        final tip = pts[i] + Offset(0, -r - u * 0.3);
        final p = Path()
          ..moveTo(pts[i].dx - r * 0.35, pts[i].dy - r * 0.8)
          ..lineTo(tip.dx, tip.dy)
          ..lineTo(pts[i].dx + r * 0.35, pts[i].dy - r * 0.8)
          ..close();
        canvas.drawPath(p, Paint()..color = _spine);
      }
    }

    // Füßchen unter dem 2. und 5. Glied, im Laufschritt abwechselnd
    final step = brain.walking ? math.sin(brain.clock * 12) : 0.0;
    for (final k in [2, 5]) {
      if (k >= pts.length) continue;
      final off = (k == 2 ? step : -step) * u * 0.35;
      canvas.drawCircle(pts[k] + Offset(off, u * 0.62), u * 0.22, Paint()..color = _body);
    }

    _head(canvas, brain.head, f, u);
    _sparks(canvas);
  }

  void _head(Canvas canvas, Offset h, double f, double u) {
    final skin = Paint()..color = _body;
    final eye = Paint()..color = const Color(0xFFFFF3B0);
    final pupil = Paint()..color = const Color(0xFF1B1B1B);
    // Hörnchen
    final horn = Paint()..color = _spine;
    if (brain.frontal) {
      canvas.drawCircle(h, u * 1.0, skin);
      for (final s in [-1.0, 1.0]) {
        canvas.drawPath(
          Path()
            ..moveTo(h.dx + s * u * 0.45, h.dy - u * 0.75)
            ..lineTo(h.dx + s * u * 0.8, h.dy - u * 1.5)
            ..lineTo(h.dx + s * u * 0.15, h.dy - u * 0.95)
            ..close(),
          horn,
        );
        canvas.drawCircle(h + Offset(s * u * 0.38, -u * 0.15), u * 0.27, eye);
        canvas.drawCircle(h + Offset(s * u * 0.38, -u * 0.12), u * 0.13, pupil);
        canvas.drawCircle(h + Offset(s * u * 0.2, u * 0.35), u * 0.06, pupil); // Nüstern
      }
      if (brain.tongue) {
        final t = Path()
          ..moveTo(h.dx, h.dy + u * 0.55)
          ..lineTo(h.dx, h.dy + u * 1.15)
          ..moveTo(h.dx, h.dy + u * 1.15)
          ..lineTo(h.dx - u * 0.18, h.dy + u * 1.35)
          ..moveTo(h.dx, h.dy + u * 1.15)
          ..lineTo(h.dx + u * 0.18, h.dy + u * 1.35);
        canvas.drawPath(t, Paint()..color = const Color(0xFFD63A4A)..style = PaintingStyle.stroke..strokeWidth = u * 0.12..strokeCap = StrokeCap.round);
      }
      return;
    }
    // Seitenansicht
    canvas.drawCircle(h, u * 0.95, skin);
    canvas.drawOval(Rect.fromCenter(center: h + Offset(f * u * 0.8, u * 0.15), width: u * 1.3, height: u * 0.8), skin);
    canvas.drawPath(
      Path()
        ..moveTo(h.dx - f * u * 0.1, h.dy - u * 0.8)
        ..lineTo(h.dx - f * u * 0.6, h.dy - u * 1.55)
        ..lineTo(h.dx + f * u * 0.25, h.dy - u * 0.9)
        ..close(),
      horn,
    );
    canvas.drawCircle(h + Offset(f * u * 0.3, -u * 0.2), u * 0.25, eye);
    canvas.drawCircle(h + Offset(f * u * 0.37, -u * 0.18), u * 0.12, pupil);
    canvas.drawCircle(h + Offset(f * u * 1.35, u * 0.0), u * 0.05, pupil);
    final open = brain.phase == DragonPhase.fire;
    if (open) {
      canvas.drawOval(Rect.fromCenter(center: h + Offset(f * u * 1.05, u * 0.38), width: u * 0.8, height: u * 0.35), Paint()..color = const Color(0xFF7A1F1F));
    }
  }

  void _sparks(Canvas canvas) {
    for (final s in brain.sparks) {
      final a = (s.life / s.maxLife).clamp(0.0, 1.0);
      final r = brain.unit * (0.15 + 0.35 * a);
      canvas.drawCircle(s.pos, r, Paint()..color = Color.lerp(const Color(0xFFFFD54A), const Color(0xFFE5532A), 1 - a)!.withValues(alpha: a));
    }
  }

  @override
  bool shouldRepaint(DragonPainter old) => false; // wird über [repaint] ausgelöst
}
