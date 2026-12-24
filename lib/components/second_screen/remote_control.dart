import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/kino/big_video.dart';
import 'package:saber/pages/kino/kino_player_page.dart';

/// Fernbedienung für das Video auf dem zweiten Bildschirm. Im Hochformat als schmaler
/// Stab, im Querformat mit zwei Hälften; beide werden auf den verfügbaren Platz skaliert.
class RemoteControl extends StatelessWidget {
  const RemoteControl({
    super.key,
    required this.video,
    required this.title,
    required this.onDevice,
    required this.onStop,
    this.live = false,
    this.onBack,
    this.onMini,
    this.onPrevious,
    this.onNext,
    this.onSpeed,
    this.speed = 1,
  });

  final BigVideo video;
  final String title;
  final bool live;

  /// Auf diesem Gerät weiterschauen.
  final VoidCallback onDevice;

  /// Anhalten und zurück zum gewohnten Bild.
  final VoidCallback onStop;
  final VoidCallback? onBack, onMini, onPrevious, onNext;
  final ValueChanged<double>? onSpeed;
  final double speed;

  static const _ink = Colors.white;
  static const _soft = Color(0xFF2E3036);

  Widget _key(String id, IconData icon, String tip, VoidCallback? onTap, {double size = 30, Color background = _soft}) => IconButton(
    key: Key(id),
    tooltip: tip,
    iconSize: size,
    style: IconButton.styleFrom(backgroundColor: background, foregroundColor: _ink, disabledForegroundColor: Colors.white24, disabledBackgroundColor: _soft),
    icon: Icon(icon),
    onPressed: onTap,
  );

  Widget _head() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _key('remote-back', Icons.arrow_back, 'Zurück (Film beenden)', onBack, size: 22),
          _key('remote-stop', Icons.stop, 'Stopp: zurück zum gewohnten Bild', onStop, size: 26, background: const Color(0xFFB3261E)),
          _key('remote-mini', Icons.picture_in_picture_alt, 'Verkleinern und weiterarbeiten', onMini, size: 22),
        ],
      ),
      const SizedBox(height: 10),
      Text(title, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _ink, fontSize: 16)),
    ],
  );

  Widget _time() {
    if (live) return const Padding(padding: EdgeInsets.all(10), child: Text('LIVE', style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold)));
    final max = video.duration.inMilliseconds <= 0 ? 1.0 : video.duration.inMilliseconds.toDouble();
    const small = TextStyle(color: Colors.white70, fontSize: 12);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Slider(
          key: const Key('remote-seek'),
          value: video.position.inMilliseconds.clamp(0, max.toInt()).toDouble(),
          max: max,
          onChanged: (v) => unawaited(video.seekTo(Duration(milliseconds: v.toInt()))),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [Text(KinoPlayerPage.clock(video.position), style: small), Text(KinoPlayerPage.clock(video.duration), style: small)],
          ),
        ),
      ],
    );
  }

  /// Steuerkreuz: Mitte Wiedergabe/Pause, links/rechts spulen, oben/unten Lautstärke.
  Widget _pad() => SizedBox(
    width: 230,
    height: 230,
    child: DecoratedBox(
      decoration: const BoxDecoration(color: Color(0xFF23252A), shape: BoxShape.circle),
      child: Stack(
        children: [
          Align(alignment: const Alignment(0, -0.94), child: _key('remote-vol-up', Icons.volume_up, 'Lauter', () => unawaited(video.volume(1)))),
          Align(alignment: const Alignment(0, 0.94), child: _key('remote-vol-down', Icons.volume_down, 'Leiser', () => unawaited(video.volume(-1)))),
          Align(alignment: const Alignment(-0.94, 0), child: _key('remote-back10', Icons.replay_10, '10 Sekunden zurück', live ? null : () => unawaited(video.seekTo(video.position - const Duration(seconds: 10))))),
          Align(alignment: const Alignment(0.94, 0), child: _key('remote-fwd30', Icons.forward_30, '30 Sekunden vor', live ? null : () => unawaited(video.seekTo(video.position + const Duration(seconds: 30))))),
          Center(child: _key('remote-play', video.playing ? Icons.pause : Icons.play_arrow, 'Abspielen / Pause', () => unawaited(video.playPause()), size: 46, background: const Color(0xFF3F6FB5))),
        ],
      ),
    ),
  );

  Widget _bottom() {
    final level = BigVideo.boostLevels.indexOf(BigVideo.boost);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _key('remote-prev', Icons.skip_previous, live ? 'Vorheriger Sender' : 'Vorherige Folge', onPrevious),
            _key('remote-device', Icons.tv_off, 'Auf diesem Gerät weiterschauen', onDevice),
            _key('remote-next', Icons.skip_next, live ? 'Nächster Sender' : 'Nächste Folge', onNext),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            TextButton.icon(
              key: const Key('remote-boost'),
              onPressed: () => unawaited(video.cycleBoost()),
              icon: const Icon(Icons.graphic_eq, color: _ink),
              label: Text('Ton: ${const ['normal', 'laut', 'sehr laut'][level < 0 ? 0 : level]}', style: const TextStyle(color: _ink)),
            ),
            if (onSpeed != null && !live)
              PopupMenuButton<double>(
                tooltip: 'Geschwindigkeit',
                initialValue: speed,
                onSelected: onSpeed,
                icon: const Icon(Icons.speed, color: _ink),
                itemBuilder: (_) => [for (final s in const [0.75, 1.0, 1.25, 1.5, 2.0]) PopupMenuItem(value: s, child: Text('${s}x'))],
              ),
          ],
        ),
      ],
    );
  }

  Widget _body(Widget child, Size size) => Container(
    width: size.width,
    height: size.height,
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(color: const Color(0xFF17181C), borderRadius: BorderRadius.circular(44), border: Border.all(color: Colors.white12, width: 2)),
    child: child,
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: video,
    builder: (context, _) => LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth > box.maxHeight;
        final remote = wide
            ? _body(
                Row(
                  children: [
                    Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [_head(), _time(), _bottom()])),
                    const SizedBox(width: 24),
                    _pad(),
                  ],
                ),
                const Size(660, 370),
              )
            : _body(Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [_head(), _time(), _pad(), _bottom()]), const Size(340, 640));
        return Center(
          // Auf großen Schirmen wächst die Fernbedienung mit, aber nicht ins Riesige.
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: wide ? 990 : 510, maxHeight: wide ? 560 : 960),
            child: Padding(padding: const EdgeInsets.all(8), child: FittedBox(child: remote)),
          ),
        );
      },
    ),
  );
}
