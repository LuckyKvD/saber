import 'package:material_ui/material_ui.dart';
import 'package:saber/data/kino/kino_player_service.dart';
import 'package:saber/pages/kino/kino_player_page.dart';
import 'package:video_player/video_player.dart';

/// Liegt über der ganzen App: schwebendes, verschiebbares Mini-Fenster für den laufenden Film
/// und im System-Bild-in-Bild das Vollbild des Films.
class KinoMiniOverlay extends StatefulWidget {
  const KinoMiniOverlay({super.key, required this.child});

  final Widget child;

  @override
  State<KinoMiniOverlay> createState() => _KinoMiniOverlayState();
}

class _KinoMiniOverlayState extends State<KinoMiniOverlay> with WidgetsBindingObserver {
  final svc = KinoPlayerService.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    svc.addListener(_changed);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    svc.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) svc.onAppPaused();
    if (state == AppLifecycleState.resumed) svc.onAppResumed();
  }

  double _aspect() {
    final c = svc.controller;
    final a = c?.value.aspectRatio ?? 0;
    return a <= 0 ? 16 / 9 : a;
  }

  void _expand() {
    final f = svc.file;
    if (f == null) return;
    final nav = kinoNavigatorKey.currentState;
    if (nav == null) return;
    nav.push(MaterialPageRoute<void>(builder: (_) => KinoPlayerPage(file: f, title: svc.title, queue: svc.queue, overview: svc.overview)));
  }

  Widget _icon(IconData i, VoidCallback onTap, {Key? key}) => InkResponse(
    key: key,
    onTap: onTap,
    radius: 20,
    child: Padding(padding: const EdgeInsets.all(6), child: Icon(i, color: Colors.white, size: 22)),
  );

  Widget _mini(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final w = svc.miniWidth.clamp(160.0, size.width - 8);
    final h = w / _aspect();
    final maxX = (size.width - w).clamp(0.0, double.infinity);
    final maxY = (size.height - h - pad.bottom).clamp(0.0, double.infinity);
    final pos = Offset(svc.miniPos.dx.clamp(0.0, maxX), svc.miniPos.dy.clamp(pad.top, maxY < pad.top ? pad.top : maxY));
    final c = svc.controller;
    return Positioned(
      left: pos.dx,
      top: pos.dy,
      width: w,
      height: h,
      child: GestureDetector(
        onPanUpdate: (d) {
          svc.miniPos = Offset(pos.dx + d.delta.dx, pos.dy + d.delta.dy);
          setState(() {});
        },
        child: Material(
          key: const Key('kino-mini'),
          elevation: 10,
          color: Colors.black,
          borderRadius: BorderRadius.circular(10),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (svc.remote)
                const Center(child: Icon(Icons.tv, color: Colors.white54, size: 40))
              else if (c != null && c.value.isInitialized)
                VideoPlayer(c)
              else
                const Center(child: CircularProgressIndicator()),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: DecoratedBox(
                  decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Colors.black87, Colors.transparent])),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _icon(svc.playing ? Icons.pause : Icons.play_arrow, svc.playPause, key: const Key('kino-mini-play')),
                      _icon(Icons.photo_size_select_small, svc.cycleMiniSize, key: const Key('kino-mini-size')),
                      _icon(Icons.open_in_full, _expand, key: const Key('kino-mini-expand')),
                      _icon(Icons.close, svc.close, key: const Key('kino-mini-close')),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = svc.controller;
    return Stack(
      textDirection: TextDirection.ltr,
      children: [
        Positioned.fill(child: widget.child),
        if (svc.active && svc.mini && !svc.inPip) _mini(context),
        if (svc.active && svc.inPip)
          Positioned.fill(
            child: ColoredBox(
              color: Colors.black,
              child: Center(child: c != null && c.value.isInitialized ? AspectRatio(aspectRatio: _aspect(), child: VideoPlayer(c)) : const CircularProgressIndicator()),
            ),
          ),
      ],
    );
  }
}
