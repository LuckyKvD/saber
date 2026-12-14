import 'dart:io';
import 'dart:math';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/figure_images.dart';
import 'package:saber/data/prefs.dart';

/// Tempo der Computerzüge und Hand. In Tests (außer wenn [forceHand] gesetzt ist) gibt es keine Verzögerung.
class GameTempo {
  GameTempo._();

  static bool forceHand = false;

  static bool get _testing => Platform.environment.containsKey('FLUTTER_TEST') && !forceHand;

  static double get factor {
    if (_testing) return 0;
    return switch (stows.gameSpeed.value) {
      0 => 1.7,
      2 => 0.5,
      _ => 1.0,
    };
  }

  /// Dauer in Millisekunden, am eingestellten Tempo skaliert.
  static Duration ms(int base) => Duration(milliseconds: (base * factor).round());

  /// Soll die Hand die Züge des Computers ausführen?
  static bool get handOn => stows.gameHand.value && !_testing;
}

/// Steuert die [AiHandOverlay]: Hand zu einer Stelle führen, mit einer Figur ziehen, wieder wegnehmen.
class AiHandController {
  _AiHandOverlayState? _s;

  bool get attached => _s != null && _s!.mounted;
  Size get size => _s?._size ?? Size.zero;

  Future<void> reach(Offset p) => _s?._reach(p) ?? Future.value();
  Future<void> drag(Offset p, Duration d, {Widget? ghost, double ghostSize = 0}) => _s?._drag(p, d, ghost, ghostSize) ?? Future.value();
  Future<void> leave() => _s?._leave() ?? Future.value();
}

/// Legt sich über das Brett (nicht antippbar) und zeigt die Hand. Ohne Handbilder erscheint nur ein runder Zeiger.
class AiHandOverlay extends StatefulWidget {
  const AiHandOverlay({super.key, required this.controller});

  final AiHandController controller;

  @override
  State<AiHandOverlay> createState() => _AiHandOverlayState();
}

class _AiHandOverlayState extends State<AiHandOverlay> with SingleTickerProviderStateMixin {
  static const _names = ['hand_oben', 'hand_rechts', 'hand_links', 'hand_unten'];

  /// Fingerspitze im Bild (Anteil von Breite und Höhe).
  static const _tips = [Offset(0.53, 0.86), Offset(0.03, 0.36), Offset(0.97, 0.36), Offset(0.47, 0.14)];

  late final AnimationController _ctl = AnimationController(vsync: this);
  var _size = Size.zero;
  var _pos = Offset.zero;
  var _from = Offset.zero;
  var _to = Offset.zero;
  var _fa = 0.0;
  var _fb = 0.0;
  var _orient = 0;
  var _entry = Offset.zero;
  Widget? _ghost;
  var _ghostSize = 0.0;
  var _visible = false;

  double get _hs => min(_size.width, _size.height) * 0.34;

  @override
  void initState() {
    super.initState();
    widget.controller._s = this;
  }

  @override
  void dispose() {
    if (widget.controller._s == this) widget.controller._s = null;
    _ctl.dispose();
    super.dispose();
  }

  Future<void> _go(Offset to, Duration d, double fadeTo) async {
    if (!mounted) return;
    _from = _pos;
    _to = to;
    _fa = _visible ? _fb : 0;
    _fb = fadeTo;
    _visible = true;
    _ctl.duration = d.inMilliseconds < 1 ? const Duration(milliseconds: 1) : d;
    try {
      await _ctl.forward(from: 0);
    } on TickerCanceled {
      return;
    }
    if (!mounted) return;
    setState(() {
      _pos = _to;
      _fa = _fb;
    });
  }

  Future<void> _reach(Offset p) async {
    final hs = _hs;
    if (!_visible || _fb == 0) {
      final w = _size.width;
      final h = _size.height;
      final dist = {0: p.dy, 1: w - p.dx, 2: p.dx, 3: h - p.dy};
      final edge = dist.entries.reduce((a, b) => a.value <= b.value ? a : b).key;
      _orient = edge;
      _entry = switch (edge) {
        0 => Offset(p.dx, -hs * 0.3),
        1 => Offset(w + hs * 0.3, p.dy),
        2 => Offset(-hs * 0.3, p.dy),
        _ => Offset(p.dx, h + hs * 0.3),
      };
      _pos = _entry;
      _fb = 0;
      _visible = false;
    }
    await _go(p, GameTempo.ms(520), 1);
  }

  Future<void> _drag(Offset p, Duration d, Widget? ghost, double ghostSize) async {
    setState(() {
      _ghost = ghost;
      _ghostSize = ghostSize;
    });
    await _go(p, d, 1);
  }

  Future<void> _leave() async {
    if (!_visible) return;
    setState(() => _ghost = null);
    await _go(_entry, GameTempo.ms(420), 0);
    if (mounted) setState(() => _visible = false);
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, box) {
          _size = box.biggest;
          return ListenableBuilder(
            listenable: Listenable.merge([_ctl, FigureImages.instance]),
            builder: (context, _) {
              if (!_visible) return const SizedBox.expand();
              final t = Curves.easeInOut.transform(_ctl.isAnimating || _ctl.value > 0 ? _ctl.value : 1);
              final pos = Offset.lerp(_from, _to, t)!;
              final op = (_fa + (_fb - _fa) * t).clamp(0.0, 1.0).toDouble();
              final hs = _hs;
              final img = FigureImages.instance.get(_names[_orient], width: 256);
              final tip = _tips[_orient];
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  if (_ghost != null) Positioned(left: pos.dx - _ghostSize / 2, top: pos.dy - _ghostSize / 2, width: _ghostSize, height: _ghostSize, child: _ghost!),
                  Positioned(
                    key: const Key('ai-hand'),
                    left: pos.dx - tip.dx * hs,
                    top: pos.dy - tip.dy * hs,
                    width: hs,
                    height: hs,
                    child: Opacity(
                      opacity: op,
                      child: img == null
                          ? Align(
                              alignment: Alignment(tip.dx * 2 - 1, tip.dy * 2 - 1),
                              child: Container(width: hs * 0.28, height: hs * 0.28, decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white, border: Border.all(color: Colors.lightBlueAccent, width: 3))),
                            )
                          : Image(image: img, width: hs, height: hs, fit: BoxFit.contain, gaplessPlayback: true),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
