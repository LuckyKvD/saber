import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/diary.dart';
import 'package:saber/components/second_screen/remote_control.dart';
import 'package:saber/data/kino/big_video.dart';
import 'package:saber/data/pptx/second_screen.dart';
import 'package:video_player/video_player.dart';

/// Videos eines Tagebucheintrags: Liste, Abspielen, Löschen.
class DiaryVideosPage extends StatefulWidget {
  const DiaryVideosPage({super.key, required this.path});

  /// Eintrag ohne Dateiendung.
  final String path;

  @override
  State<DiaryVideosPage> createState() => _DiaryVideosPageState();
}

class _DiaryVideosPageState extends State<DiaryVideosPage> {
  late List<File> videos = Diary.videosOf(widget.path);

  String _size(File f) {
    final mb = f.lengthSync() / (1024 * 1024);
    return '${mb.toStringAsFixed(mb < 10 ? 1 : 0)} MB';
  }

  Future<void> _delete(File f) async {
    final ok = await showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Video löschen?'),
        content: const Text('Das Video wird endgültig entfernt.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Löschen')),
        ],
      ),
    );
    if (ok != true) return;
    await Diary.deleteVideo(f);
    if (mounted) setState(() => videos = Diary.videosOf(widget.path));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Videos · ${Diary.baseName(widget.path)}')),
      body: videos.isEmpty
          ? const Center(child: Text('Keine Videos'))
          : ListView(
              children: [
                for (final (i, f) in videos.indexed)
                  ListTile(
                    leading: const Icon(Icons.play_circle_outline),
                    title: Text('Video ${i + 1}'),
                    subtitle: Text(_size(f)),
                    trailing: IconButton(tooltip: 'Löschen', icon: const Icon(Icons.delete_outline), onPressed: () => _delete(f)),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DiaryVideoPlayerPage(file: f))),
                  ),
              ],
            ),
    );
  }
}

class DiaryVideoPlayerPage extends StatefulWidget {
  const DiaryVideoPlayerPage({super.key, required this.file});
  final File file;

  @override
  State<DiaryVideoPlayerPage> createState() => _DiaryVideoPlayerPageState();
}

class _DiaryVideoPlayerPageState extends State<DiaryVideoPlayerPage> {
  VideoPlayerController? _ctl;
  File? _plain;
  Object? _error;

  /// Zweiter Bildschirm: Dort läuft das Video, hier stehen die Knöpfe.
  final _big = BigVideo();

  VideoPlayerController get _c => _ctl!;

  @override
  void initState() {
    super.initState();
    _big.addListener(_onBig);
    _start();
  }

  /// Das Video liegt verschlüsselt auf dem Gerät: für die Wiedergabe entsteht eine
  /// Klartext-Zwischendatei, die beim Verlassen der Seite gelöscht wird.
  Future<void> _start() async {
    try {
      final plain = await Diary.decryptedCopy(widget.file);
      _plain = plain;
      if (!mounted) {
        unawaited(plain.delete());
        return;
      }
      final c = VideoPlayerController.file(plain);
      _ctl = c;
      await c.initialize();
      if (!mounted) return;
      c.addListener(() {
        if (mounted) setState(() {});
      });
      setState(() {});
      unawaited(c.play());
    } on Object catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _toggleBig() async {
    final c = _ctl;
    final plain = _plain;
    if (c == null || plain == null) return;
    if (_big.active) {
      _big.onLost = null;
      final at = await _big.close();
      await c.seekTo(at);
      if (mounted) setState(() {});
      return;
    }
    if (await _big.open(Uri.file(plain.path).toString(), start: c.value.position)) {
      await c.pause();
      _big.onLost = () {
        if (mounted) setState(() {});
      };
      if (mounted) setState(() {});
      return;
    }
    final opened = await SecondScreen.choose();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(opened ? 'Bildschirm verbinden, dann noch einmal auf das Fernseher-Zeichen tippen.' : 'Kein zweiter Bildschirm verbunden.')));
  }

  void _onBig() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _big.removeListener(_onBig);
    unawaited(_big.close());
    _ctl?.dispose();
    final p = _plain;
    if (p != null) {
      try {
        p.deleteSync();
      } on FileSystemException {
        // wird beim nächsten Start aufgeräumt
      }
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = _ctl?.value;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        actions: [
          if (v != null && v.isInitialized && !_big.active)
            IconButton(key: const Key('diary-video-big'), tooltip: 'Auf zweitem Bildschirm abspielen', icon: const Icon(Icons.tv), onPressed: _toggleBig),
        ],
      ),
      body: _error != null
          ? const Center(child: Text('Video lässt sich nicht abspielen.', style: TextStyle(color: Colors.white)))
          : v == null || !v.isInitialized
          ? const Center(child: CircularProgressIndicator())
          : _big.active
          ? SafeArea(
              child: RemoteControl(
                video: _big,
                title: 'Tagebuch-Video',
                onDevice: _toggleBig,
                onStop: _toggleBig,
              ),
            )
          : Column(
              children: [
                Expanded(
                  child: GestureDetector(
                    onTap: () => v.isPlaying ? _c.pause() : _c.play(),
                    child: Center(child: AspectRatio(aspectRatio: v.aspectRatio, child: VideoPlayer(_c))),
                  ),
                ),
                VideoProgressIndicator(_c, allowScrubbing: true, padding: const EdgeInsets.all(12)),
                IconButton(
                  iconSize: 40,
                  color: Colors.white,
                  icon: Icon(v.isPlaying ? Icons.pause_circle : Icons.play_circle),
                  onPressed: () => v.isPlaying ? _c.pause() : _c.play(),
                ),
                const SizedBox(height: 12),
              ],
            ),
    );
  }
}
