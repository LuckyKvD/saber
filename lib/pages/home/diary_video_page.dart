import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/diary.dart';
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
    final ok = await showDialog<bool>(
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
    try {
      await f.delete();
    } on FileSystemException {
      // bleibt in der Liste, wenn es nicht ging
    }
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
  late final VideoPlayerController _c = VideoPlayerController.file(widget.file);
  Object? _error;

  @override
  void initState() {
    super.initState();
    _c.initialize().then((_) {
      if (!mounted) return;
      setState(() {});
      _c.play();
    }).catchError((Object e) {
      if (mounted) setState(() => _error = e);
    });
    _c.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = _c.value;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
      body: _error != null
          ? const Center(child: Text('Video lässt sich nicht abspielen.', style: TextStyle(color: Colors.white)))
          : !v.isInitialized
          ? const Center(child: CircularProgressIndicator())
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
