import 'package:saber/data/prefs.dart';
import 'package:saber/components/dock/dock_quiet.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show WidgetsBindingObserver;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/dash/dash_defaults.dart';
import 'package:saber/data/dash/dash_layout.dart';
import 'package:saber/data/kino/kino_formats.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/kino/kino_player_service.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/pages/home/dash/dash_host.dart';
import 'package:saber/pages/home/dash/dash_registry.dart';
import 'package:saber/pages/home/dash/dash_widgets.dart' show DashCard;
import 'package:saber/pages/kino/kino_player_page.dart';
import 'package:video_player/video_player.dart';

// ------------------------------------------------------------ Player-Abstraktion

/// Was das Widget vom Player braucht. Die echte Umsetzung nutzt den Player des Systems
/// (video_player: auf Android ExoPlayer/Media3 mit Hardware-Dekodierung); Tests setzen einen Ersatz ein.
abstract class KinoPlayback extends ChangeNotifier {
  Future<void> open(String uri);
  Duration get position;
  Duration get duration;
  bool get playing;
  double get aspectRatio;
  Future<void> play();
  Future<void> pause();
  Future<void> seekTo(Duration d);
  Future<void> setVolume(double v);
  Widget view();
  Future<void> close();
}

class VideoPlayerPlayback extends KinoPlayback {
  VideoPlayerController? _c;

  @override
  Future<void> open(String uri) async {
    final c = VideoPlayerController.contentUri(Uri.parse(uri), viewType: stows.videoNative.value ? VideoViewType.platformView : VideoViewType.textureView);
    _c = c;
    await c.initialize();
    c.addListener(notifyListeners);
  }

  @override
  Duration get position => _c?.value.position ?? Duration.zero;
  @override
  Duration get duration => _c?.value.duration ?? Duration.zero;
  @override
  bool get playing => _c?.value.isPlaying ?? false;
  @override
  double get aspectRatio => (_c?.value.aspectRatio ?? 16 / 9) <= 0 ? 16 / 9 : (_c?.value.aspectRatio ?? 16 / 9);
  @override
  Future<void> play() async => _c?.play();
  @override
  Future<void> pause() async => _c?.pause();
  @override
  Future<void> seekTo(Duration d) async => _c?.seekTo(d);
  @override
  Future<void> setVolume(double v) async => _c?.setVolume(v);
  @override
  Widget view() => VideoPlayer(_c!);

  @override
  Future<void> close() async {
    final c = _c;
    _c = null;
    c?.removeListener(notifyListeners);
    await c?.dispose();
  }
}

/// Austauschbare Verbindungen (für Tests).
abstract final class DashKinoDeps {
  static KinoPlayback Function() newPlayback = VideoPlayerPlayback.new;
  static KinoLibrary Function() library = () => KinoLibrary.instance;
  static Future<void> Function() ensureLoaded = () => KinoLibrary.instance.load();
  static Future<File?> Function(KinoFile f) still = (f) => KinoLibrary.instance.stillFor(f);

  /// Gemerkte Position in Millisekunden und Speichern der Position.
  static int Function(KinoFile f) resumeMs = (f) => KinoLibrary.instance.progressOf(f).posMs;
  static Future<void> Function(KinoFile f, int posMs, int durMs) saveProgress = (f, p, d) => KinoLibrary.instance.saveProgress(f, p, d);

  /// Pausiert den Kino-Player der Kino-Seite, damit nie zwei Videos laufen.
  static void Function() pauseGlobalPlayer = () {
    if (KinoPlayerService.instance.remote) return;
    final c = KinoPlayerService.instance.controller;
    if (c != null && c.value.isPlaying) unawaited(c.pause());
  };
}

// ------------------------------------------------------------------ Anmeldung

void registerDashKino() {
  DashRegistry.register(
    const DashWidgetType(
      id: DashTypes.kino,
      name: 'Kino',
      description: 'Ein Film aus deiner Kino-Rubrik direkt auf der Startseite: Tippen spielt (stumm), Doppeltipp Vollbild.',
      icon: Icons.movie,
      minW: 3,
      minH: 2,
      defW: 5,
      defH: 4,
      maxW: 12,
      maxH: 10,
      builder: _kino,
      settings: _kinoSettings,
    ),
  );
}

Widget _kino(BuildContext context, DashHost host, DashItem item, DashSize size) {
  final key = item.settings['film'] as String?;
  if (key == null || key.isEmpty) {
    return DashCard(icon: Icons.movie, title: 'Kino', child: ListTile(key: const Key('dash-pick'), leading: const Icon(Icons.add_circle_outline), title: const Text('Film wählen'), onTap: () => host.configure(item)));
  }
  return KinoWidgetBody(key: ValueKey('kino-${item.id}-$key'), entryKey: key, editing: host.editing, compact: size.compact, onOpenKino: () => context.push(RoutePaths.kino));
}

/// Passende Datei zum Eintrag: beim Film die Datei, bei Serien die erste ungesehene Folge.
KinoFile? kinoFileFor(KinoLibrary lib, KinoEntry e) {
  if (e.files.isEmpty) return null;
  if (!e.isSeries) return e.files.first;
  final all = [for (final l in e.seasons.values) ...l];
  return all.where((f) => !(lib.progress[f.rel]?.watched ?? false)).firstOrNull ?? all.first;
}

// ---------------------------------------------------------------- Einstellungen

Future<Map<String, dynamic>?> _kinoSettings(BuildContext context, DashHost host, DashItem item) async {
  await DashKinoDeps.ensureLoaded();
  if (!context.mounted) return null;
  final lib = DashKinoDeps.library();
  if (lib.rootUri == null) {
    await showDialog<void>(useRootNavigator: false, 
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Kino'),
        content: const Text('Es ist noch kein Filmordner freigegeben. Öffne die Kino-Rubrik und wähle den Ordner (interner Speicher oder SD-Karte) einmal aus.'),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
      ),
    );
    return null;
  }
  final entries = [...lib.entries]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  var chosen = item.settings['film'] as String?;
  var filter = '';
  return showDialog<Map<String, dynamic>>(useRootNavigator: false, 
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        final shown = [for (final e in entries) if (filter.isEmpty || e.title.toLowerCase().contains(filter)) e];
        return AlertDialog(
          title: const Text('Film wählen'),
          content: SizedBox(
            width: 400,
            height: 460,
            child: Column(
              children: [
                TextField(contextMenuBuilder: federContextMenu, decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Suchen'), onChanged: (v) => set(() => filter = v.trim().toLowerCase())),
                Expanded(
                  child: shown.isEmpty
                      ? const Center(child: Text('Keine Filme gefunden.'))
                      : ListView.builder(
                          itemCount: shown.length,
                          itemBuilder: (_, i) {
                            final e = shown[i];
                            final f = kinoFileFor(lib, e);
                            final fmt = f == null ? KinoFormat.no : kinoFormatOf(f.rel);
                            final label = kinoFormatLabel(fmt);
                            return ListTile(
                              key: ValueKey('kino-pick-${e.key}'),
                              dense: true,
                              enabled: fmt != KinoFormat.no,
                              leading: Icon(chosen == e.key ? Icons.radio_button_checked : Icons.radio_button_unchecked),
                              title: Text('${e.title}${e.year == null ? '' : ' (${e.year})'}', maxLines: 1, overflow: TextOverflow.ellipsis),
                              subtitle: label.isEmpty ? null : Text(label),
                              trailing: fmt == KinoFormat.ok ? null : Icon(fmt == KinoFormat.no ? Icons.block : Icons.warning_amber),
                              onTap: fmt == KinoFormat.no ? null : () => set(() => chosen = e.key),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Abbrechen')),
            FilledButton(key: const Key('dash-set-ok'), onPressed: chosen == null ? null : () => Navigator.pop(c, {'film': chosen}), child: const Text('OK')),
          ],
        );
      },
    ),
  );
}

// ------------------------------------------------------------------------ Inhalt

/// Zustände: Ruhe (Standbild, kein Decoding) → Start (Tippen) → Wiedergabe. Bei Verlassen
/// (nicht sichtbar, Bearbeiten, Hintergrund, anderes Video) wird die Position gemerkt und der
/// Player freigegeben, also kein Dauer-Decoding im Ruhezustand.
class KinoWidgetBody extends StatefulWidget {
  const KinoWidgetBody({super.key, required this.entryKey, required this.editing, required this.compact, this.onOpenKino});

  final String entryKey;
  final bool editing, compact;
  final VoidCallback? onOpenKino;

  @override
  State<KinoWidgetBody> createState() => KinoWidgetBodyState();
}

class KinoWidgetBodyState extends State<KinoWidgetBody> with WidgetsBindingObserver {
  /// Es läuft immer nur ein Video: der zuletzt gestartete Besitzer.
  static KinoWidgetBodyState? _active;

  KinoEntry? _entry;
  KinoFile? _file;
  File? _still;
  String? _problem;
  bool _loading = true;
  bool _starting = false;
  bool _muted = true;
  bool _fullscreen = false;
  KinoPlayback? _pb;
  Timer? _saveTimer;
  ScrollPosition? _scroll;

  bool get isPlayerOpen => _pb != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_resolve());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final pos = Scrollable.maybeOf(context)?.position;
    if (!identical(pos, _scroll)) {
      _scroll?.removeListener(_checkVisible);
      _scroll = pos?..addListener(_checkVisible);
    }
  }

  @override
  void didUpdateWidget(covariant KinoWidgetBody old) {
    super.didUpdateWidget(old);
    if (widget.editing && !old.editing) unawaited(release());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scroll?.removeListener(_checkVisible);
    unawaited(release(rebuild: false));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) unawaited(release());
  }

  Future<void> _resolve() async {
    try {
      await DashKinoDeps.ensureLoaded();
      final lib = DashKinoDeps.library();
      if (lib.rootUri == null) {
        _set(() {
          _problem = 'Kein Filmordner freigegeben. Öffne die Kino-Rubrik und wähle den Ordner.';
          _loading = false;
        });
        return;
      }
      final e = lib.entries.where((x) => x.key == widget.entryKey).firstOrNull;
      if (e == null) {
        _set(() {
          _problem = 'Film nicht mehr in der Bibliothek (Ordner neu einlesen?).';
          _loading = false;
        });
        return;
      }
      final f = kinoFileFor(lib, e);
      _set(() {
        _entry = e;
        _file = f;
        _loading = false;
      });
      if (f != null) {
        final s = await DashKinoDeps.still(f);
        _set(() => _still = s);
      }
    } on Object catch (x) {
      _set(() {
        _problem = 'Kino nicht lesbar: $x';
        _loading = false;
      });
    }
  }

  void _set(VoidCallback f) {
    if (mounted) setState(f);
  }

  /// Läuft das Video im Widget (nicht im Vollbild), wenn es nicht mehr zu sehen ist?
  void _checkVisible() {
    if (!mounted || _pb == null || _fullscreen) return;
    final ro = context.findRenderObject();
    final sc = Scrollable.maybeOf(context);
    if (ro is! RenderBox || !ro.attached || sc == null) return;
    final vp = sc.context.findRenderObject();
    if (vp is! RenderBox || !vp.attached) return;
    final a = ro.localToGlobal(Offset.zero) & ro.size;
    final b = vp.localToGlobal(Offset.zero) & vp.size;
    final inter = a.intersect(b);
    final frac = inter.isEmpty || a.isEmpty ? 0.0 : (inter.width * inter.height) / (a.width * a.height);
    if (frac < 0.5) unawaited(release());
  }

  Future<void> start() async {
    final f = _file;
    if (f == null || _starting || _pb != null || widget.editing) return;
    _starting = true;
    _active?.release().ignore();
    _active = this;
    DashKinoDeps.pauseGlobalPlayer();
    _set(() => _problem = null);
    final pb = DashKinoDeps.newPlayback();
    try {
      await pb.open(f.uri);
      if (!mounted || _active != this) {
        await pb.close();
        return;
      }
      final resume = DashKinoDeps.resumeMs(f);
      if (resume > 5000 && resume < pb.duration.inMilliseconds) await pb.seekTo(Duration(milliseconds: resume));
      await pb.setVolume(_muted ? 0 : 1);
      await pb.play();
      pb.addListener(_onTick);
      _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) => _persist());
      _set(() => _pb = pb);
    } on Object catch (x) {
      try {
        await pb.close();
      } on Object {
        // schon weg
      }
      if (_active == this) _active = null;
      _set(() => _problem = 'Die Datei lässt sich nicht abspielen. Ist die SD-Karte eingesteckt? Sonst Format oder Codec. ($x)');
    } finally {
      _starting = false;
    }
  }

  void _onTick() {
    final pb = _pb;
    if (pb == null) return;
    if (pb.duration > Duration.zero && pb.position >= pb.duration - const Duration(milliseconds: 500) && !pb.playing) unawaited(release());
    if (mounted) setState(() {});
  }

  void _persist() {
    final pb = _pb;
    final f = _file;
    if (pb == null || f == null) return;
    unawaited(DashKinoDeps.saveProgress(f, pb.position.inMilliseconds, pb.duration.inMilliseconds));
  }

  /// Position merken und den Player freigeben.
  Future<void> release({bool rebuild = true}) async {
    final pb = _pb;
    if (pb == null) return;
    _persist();
    _saveTimer?.cancel();
    _saveTimer = null;
    pb.removeListener(_onTick);
    _pb = null;
    if (identical(_active, this)) _active = null;
    if (rebuild) _set(() {});
    try {
      await pb.pause();
      await pb.close();
    } on Object {
      // Player war schon weg
    }
  }

  Future<void> _toggleMute() async {
    _muted = !_muted;
    await _pb?.setVolume(_muted ? 0 : 1);
    _set(() {});
  }

  Future<void> _togglePlay() async {
    final pb = _pb;
    if (pb == null) return;
    if (pb.playing) {
      await pb.pause();
      _persist();
    } else {
      await pb.play();
    }
  }

  /// Stelle merken, den Player der Kachel freigeben und im Kino-Player auf dem zweiten Bildschirm weitermachen.
  Future<void> _toBigScreen() async {
    final f = _file;
    if (f == null) return;
    final title = _entry?.title ?? '';
    final nav = Navigator.of(context, rootNavigator: true);
    await release();
    if (!nav.mounted) return;
    await nav.push(MaterialPageRoute<void>(builder: (_) => KinoPlayerPage(file: f, title: title, big: true)));
  }

  Future<void> _openFullscreen() async {
    final pb = _pb;
    if (pb == null || _fullscreen) return;
    _fullscreen = true;
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => DockQuiet(child: KinoFullscreen(playback: pb, muted: _muted, onMute: _toggleMute)),
      ),
    );
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _fullscreen = false;
    _set(() {});
  }

  @override
  Widget build(BuildContext context) {
    final name = _entry?.title ?? 'Kino';
    Widget card(Widget body) => DashCard(icon: Icons.movie, title: name, child: body);
    if (_loading) return card(const SizedBox.shrink());
    if (_entry == null || _file == null) {
      return card(
        ListTile(key: const Key('dash-kino-problem'), leading: const Icon(Icons.folder_off_outlined), title: Text(_problem ?? 'Film nicht gefunden'), onTap: widget.onOpenKino),
      );
    }
    final pb = _pb;
    final cs = Theme.of(context).colorScheme;
    return card(
      ClipRRect(
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(12)),
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: Colors.black),
            if (pb != null && !_fullscreen)
              Center(child: AspectRatio(aspectRatio: pb.aspectRatio, child: pb.view()))
            else if (_still != null)
              Image.file(_still!, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink()),
            // Tippen: starten bzw. Pause; Doppeltippen: Vollbild.
            Positioned.fill(
              child: GestureDetector(
                key: const Key('dash-kino-surface'),
                behavior: HitTestBehavior.opaque,
                onTap: widget.editing ? null : (pb == null ? start : _togglePlay),
                onDoubleTap: widget.editing || pb == null ? null : _openFullscreen,
                child: const SizedBox.expand(),
              ),
            ),
            if (pb == null && !widget.compact || pb != null && !pb.playing)
              IgnorePointer(child: Center(child: Icon(_starting ? Icons.hourglass_top : Icons.play_circle_fill, size: 56, color: Colors.white.withValues(alpha: 0.9)))),
            if (_problem != null)
              Align(
                alignment: Alignment.bottomCenter,
                child: Container(key: const Key('dash-kino-error'), width: double.infinity, color: cs.errorContainer, padding: const EdgeInsets.all(8), child: Text(_problem!, style: TextStyle(color: cs.onErrorContainer), maxLines: 3, overflow: TextOverflow.ellipsis)),
              ),
            if (!widget.editing && _file != null && (pb != null || !widget.compact))
              Positioned(
                top: 4,
                left: 4,
                child: IconButton.filledTonal(key: const Key('dash-kino-big'), tooltip: 'Auf zweitem Bildschirm abspielen', icon: const Icon(Icons.tv), onPressed: _toBigScreen),
              ),
            if (pb != null)
              Positioned(
                top: 4,
                right: 4,
                child: IconButton.filledTonal(key: const Key('dash-kino-mute'), tooltip: _muted ? 'Ton an' : 'Ton aus', icon: Icon(_muted ? Icons.volume_off : Icons.volume_up), onPressed: _toggleMute),
              ),
          ],
        ),
      ),
    );
  }
}

/// Vollbild; zurück per Wischen nach oben oder unten (oder Zurück-Taste).
class KinoFullscreen extends StatefulWidget {
  const KinoFullscreen({super.key, required this.playback, required this.muted, required this.onMute});
  final KinoPlayback playback;
  final bool muted;
  final Future<void> Function() onMute;

  @override
  State<KinoFullscreen> createState() => _KinoFullscreenState();
}

class _KinoFullscreenState extends State<KinoFullscreen> {
  late bool _muted = widget.muted;

  @override
  void initState() {
    super.initState();
    widget.playback.addListener(_tick);
  }

  @override
  void dispose() {
    widget.playback.removeListener(_tick);
    super.dispose();
  }

  void _tick() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final pb = widget.playback;
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        key: const Key('dash-kino-full'),
        behavior: HitTestBehavior.opaque,
        onTap: () => pb.playing ? pb.pause() : pb.play(),
        onVerticalDragEnd: (d) {
          if ((d.primaryVelocity ?? 0).abs() > 250) Navigator.of(context).maybePop();
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(child: AspectRatio(aspectRatio: pb.aspectRatio, child: pb.view())),
            Positioned(
              top: 12,
              right: 12,
              child: IconButton.filledTonal(
                icon: Icon(_muted ? Icons.volume_off : Icons.volume_up),
                onPressed: () async {
                  await widget.onMute();
                  setState(() => _muted = !_muted);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
