import 'dart:async';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Unverschlüsselte Zwischendateien: nur im privaten Zwischenspeicher der App.
///
/// Geteiltes wird nach [shareLifetime] gelöscht (beim Sperren erst, wenn die
/// Frist um ist, damit eine laufende Übertragung nicht abreißt), alles
/// spätestens beim nächsten Start.
abstract class ArchiveTemp {
  static const shareLifetime = Duration(minutes: 10);
  static const _share = 'archive_share', _note = 'archive_note';
  static Timer? _timer;

  static Future<Directory> _cache() => getTemporaryDirectory();

  static Future<Directory> _fresh(String kind) async => Directory('${(await _cache()).path}/$kind/${DateTime.now().microsecondsSinceEpoch}');

  static Future<Directory> shareDir() => _fresh(_share);
  static Future<Directory> noteDir() => _fresh(_note);

  static void delete(Directory d) {
    try {
      if (d.existsSync()) d.deleteSync(recursive: true);
    } on Object {
      // Beim nächsten Start noch einmal.
    }
  }

  /// Nach dem Teilen: später aufräumen (auch die Kopie des Teilen-Pakets).
  static void expireShared() {
    _timer?.cancel();
    _timer = Timer(shareLifetime, () => unawaited(sweep(notes: false)));
  }

  static Future<void> sweep({bool notes = true}) async {
    try {
      final cache = (await _cache()).path;
      delete(Directory('$cache/$_share'));
      // share_plus legt beim Teilen eine eigene Kopie an.
      delete(Directory('$cache/share_plus'));
      // Notizen lesen die Datei noch, solange sie offen sein könnten.
      if (notes) delete(Directory('$cache/$_note'));
    } on Object {
      // Ohne Zwischenspeicher gibt es nichts aufzuräumen.
    }
  }
}
