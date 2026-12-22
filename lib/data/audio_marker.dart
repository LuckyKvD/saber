import 'package:saber/data/editor/page.dart';
import 'package:saber/data/voice_notes.dart';

/// Feder: Audiosymbol auf der Notizseite (Version 1.58.0). Es ist ein gewöhnliches Textfeld mit einer besonderen
/// Verknüpfung (`feder-audio:<Zeitpunkt>`); das Notizformat bleibt unverändert.
abstract class AudioMarker {
  static const prefix = 'feder-audio:';
  static const width = 190.0;
  static const height = 64.0;

  static bool isMarker(FreeTextBox box) => box.linkPath?.startsWith(prefix) ?? false;

  static String linkFor(DateTime time) => '$prefix${time.millisecondsSinceEpoch}';

  static DateTime? timeOf(FreeTextBox box) {
    if (!isMarker(box)) return null;
    final ms = int.tryParse(box.linkPath!.substring(prefix.length));
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String label(DateTime t) => '${_two(t.day)}.${_two(t.month)}. ${_two(t.hour)}:${_two(t.minute)}';

  /// Die Aufnahme zum Symbol (auch nach Umbenennen oder Verschieben); `null`, wenn es sie nicht mehr gibt.
  static VoiceNote? find(FreeTextBox box, List<VoiceNote> all) {
    final t = timeOf(box);
    for (final v in all) {
      if (v.time == t) return v;
    }
    return null;
  }
}
