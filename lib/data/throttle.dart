import 'dart:async';

/// Feder: Fasst viele Anstöße zusammen. Der erste läuft sofort, danach höchstens einer je [gap]
/// (der letzte geht nie verloren). Ohne das lud sich eine offene Seite bei jeder ankommenden
/// Datei neu, beim großen Abgleich tausendfach.
class Throttle {
  Throttle(this.run, {this.gap = const Duration(seconds: 2)});

  final void Function() run;
  final Duration gap;
  Timer? _pause;
  var _again = false;

  void call() {
    if (_pause != null) {
      _again = true;
      return;
    }
    run();
    _pause = Timer(gap, _after);
  }

  void _after() {
    _pause = null;
    if (!_again) return;
    _again = false;
    call();
  }

  void cancel() {
    _pause?.cancel();
    _pause = null;
    _again = false;
  }
}
