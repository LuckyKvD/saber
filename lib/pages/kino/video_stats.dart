import 'dart:async';
import 'dart:ui';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/kino/kino_player_service.dart';

/// Messwerte zur Wiedergabe (zum Eingrenzen von Ruckeln): gezeichnete Bilder von Feder je
/// Sekunde, längste Zeichenzeit, Nachlade-Unterbrechungen und Bildgröße des Videos.
class VideoStats extends StatefulWidget {
  const VideoStats({super.key, required this.native});

  /// Video läuft über die Android-Oberfläche.
  final bool native;

  @override
  State<VideoStats> createState() => _VideoStatsState();
}

class _VideoStatsState extends State<VideoStats> {
  var _frames = 0;
  var _slow = 0;
  var _worstBuild = 0;
  var _worstRaster = 0;
  var _stalls = 0;
  var _buffering = false;
  late final Timer _timer;
  var _text = 'Messe …';

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    KinoPlayerService.instance.addListener(_onPlayer);
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _report());
  }

  @override
  void dispose() {
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    KinoPlayerService.instance.removeListener(_onPlayer);
    _timer.cancel();
    super.dispose();
  }

  void _onTimings(List<FrameTiming> timings) {
    for (final t in timings) {
      _frames++;
      final b = t.buildDuration.inMilliseconds, r = t.rasterDuration.inMilliseconds;
      if (b > _worstBuild) _worstBuild = b;
      if (r > _worstRaster) _worstRaster = r;
      if (b + r > 20) _slow++;
    }
  }

  void _onPlayer() {
    final now = KinoPlayerService.instance.controller?.value.isBuffering ?? false;
    if (now && !_buffering) _stalls++;
    _buffering = now;
  }

  void _report() {
    final size = KinoPlayerService.instance.controller?.value.size ?? Size.zero;
    setState(() {
      _text = 'Darstellung: ${widget.native ? 'Android' : 'Feder'}\n'
          'Video ${size.width.round()}×${size.height.round()}\n'
          'Feder-Bilder/s: ${(_frames / 2).round()} (langsam: $_slow)\n'
          'längstes: Aufbau $_worstBuild ms, Zeichnen $_worstRaster ms\n'
          'Nachladen: $_stalls ×';
      _frames = 0;
      _slow = 0;
      _worstBuild = 0;
      _worstRaster = 0;
    });
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Container(
      key: const Key('kino-stats'),
      padding: const EdgeInsets.all(8),
      color: Colors.black87,
      child: Text(_text, style: const TextStyle(color: Colors.white, fontSize: 12)),
    ),
  );
}
