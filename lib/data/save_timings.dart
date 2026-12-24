/// Wie lange die Schritte des letzten Speicherns gedauert haben (zur Fehlersuche, nur im Speicher).
abstract class SaveTimings {
  static final _ms = <String, int>{};

  static void clear() => _ms.clear();

  static Future<T> time<T>(String step, Future<T> Function() work) async {
    final clock = Stopwatch()..start();
    try {
      return await work();
    } finally {
      _ms[step] = (_ms[step] ?? 0) + clock.elapsedMilliseconds;
    }
  }

  static String seconds(int ms) => '${(ms / 1000).toStringAsFixed(1).replaceAll('.', ',')} s';

  static String get summary => [for (final e in _ms.entries) '${e.key}: ${seconds(e.value)}'].join('\n');
}
