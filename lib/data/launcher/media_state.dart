import 'package:flutter/foundation.dart';

/// Eine laufende oder pausierte Wiedergabe einer anderen App (Mediensitzung).
@immutable
class MediaItem {
  const MediaItem({required this.package, required this.title, required this.artist, required this.playing});

  final String package;
  final String title;
  final String artist;
  final bool playing;

  factory MediaItem.fromMap(Map<Object?, Object?> m) => MediaItem(
    package: m['package']! as String,
    title: (m['title'] as String?) ?? '',
    artist: (m['artist'] as String?) ?? '',
    playing: m['playing'] == true,
  );

  @override
  bool operator ==(Object other) =>
      other is MediaItem && other.package == package && other.title == title && other.artist == artist && other.playing == playing;

  @override
  int get hashCode => Object.hash(package, title, artist, playing);
}

abstract class MediaPick {
  /// Welcher Player angezeigt wird: der gewählte, solange es ihn gibt, sonst der erste spielende, sonst der erste.
  static int index(List<MediaItem> items, String? selected) {
    if (items.isEmpty) return -1;
    final s = selected == null ? -1 : items.indexWhere((i) => i.package == selected);
    if (s >= 0) return s;
    final p = items.indexWhere((i) => i.playing);
    return p >= 0 ? p : 0;
  }
}
