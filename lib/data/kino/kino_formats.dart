/// Ob eine Videodatei mit dem Android-Player (Media3/ExoPlayer, Hardware-Dekodierung) abspielbar ist.
/// Das ist nur eine Einschätzung nach der Dateiendung: Ob Bild- und Tonformat (z. B. HEVC, AC3, DTS)
/// laufen, hängt vom Gerät ab und zeigt sich erst beim Abspielen.
enum KinoFormat {
  /// Gängige Behälter, die Android in der Regel abspielt.
  ok,

  /// Behälter, die oft Probleme machen (Player kann sie nur teilweise).
  maybe,

  /// Behälter, die der Player nicht liest.
  no,
}

KinoFormat kinoFormatOf(String fileName) {
  final dot = fileName.lastIndexOf('.');
  final ext = dot < 0 ? '' : fileName.substring(dot + 1).toLowerCase();
  const ok = {'mp4', 'm4v', 'mov', 'mkv', 'webm', '3gp', 'ts', 'm2ts', 'mts'};
  const maybe = {'avi', 'mpg', 'mpeg', 'vob', 'flv', 'ogv', 'divx', 'm2v'};
  if (ok.contains(ext)) return KinoFormat.ok;
  if (maybe.contains(ext)) return KinoFormat.maybe;
  return KinoFormat.no;
}

String kinoFormatLabel(KinoFormat f) => switch (f) {
  KinoFormat.ok => '',
  KinoFormat.maybe => 'Format evtl. nicht abspielbar',
  KinoFormat.no => 'Format nicht abspielbar',
};
