import 'dart:async';

/// Merkt, welche Arbeitskopien gerade in einem Editor offen sind. Erst wenn der
/// Editor geschlossen und fertig gespeichert ist, darf zurückgeschrieben werden.
abstract class EditSessions {
  static final _open = <String, int>{};
  static final _waiting = <String, List<Completer<void>>>{};

  /// [path] ohne Endung.
  static void open(String path) => _open[path] = (_open[path] ?? 0) + 1;

  static bool isOpen(String path) => _open.containsKey(path);

  static final _editorGone = <String, List<Completer<void>>>{};

  /// Meldet, dass der Editor zu [path] zu ist (nur noch der Auftraggeber hält die Sitzung).
  /// Nötig, weil ein per push geöffnetes Fenster nie „zurückkehrt“, wenn die obere Leiste
  /// oder ein Reiter es per go() ablöst.
  static Future<void> editorGone(String path) {
    final c = Completer<void>();
    (_editorGone[path] ??= []).add(c);
    return c.future;
  }

  /// Gibt [path] frei, sobald [lastWrite] abgeschlossen ist.
  static void close(String path, [Future<void>? lastWrite]) {
    void release() {
      final left = (_open[path] ?? 1) - 1;
      if (left <= 1) {
        for (final c in _editorGone.remove(path) ?? const <Completer<void>>[]) {
          c.complete();
        }
      }
      if (left > 0) {
        _open[path] = left;
        return;
      }
      _open.remove(path);
      for (final c in _waiting.remove(path) ?? const <Completer<void>>[]) {
        c.complete();
      }
    }

    if (lastWrite == null) {
      release();
    } else {
      unawaited(lastWrite.then((_) => release(), onError: (Object _) => release()));
    }
  }

  static Future<void> closed(String path) {
    if (!isOpen(path)) return Future.value();
    final c = Completer<void>();
    (_waiting[path] ??= []).add(c);
    return c.future;
  }
}
