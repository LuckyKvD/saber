import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/nextcloud/saber_syncer.dart';
import 'package:saber/data/nextcloud/sync_progress.dart';
import 'package:saber/data/prefs.dart';

/// Kleine Sync-Wolke für die obere Leiste (Feder).
///
/// Bewusst eigenständig und defensiv: Sie hört nur auf die Übertragungsströme
/// (die auch andere Stellen mehrfach abonnieren) und fragt sonst alle paar
/// Sekunden den Stand ab. Der vorhandene `SyncingButton` bleibt unverändert,
/// weil er seine Warteschlangen-Ströme nur einmal abonnieren darf.
class NavSyncCloud extends StatefulWidget {
  const NavSyncCloud({super.key, this.color = const Color(0xFFD9DFEA)});

  final Color color;

  @override
  State<NavSyncCloud> createState() => _NavSyncCloudState();
}

enum _Cloud { off, idle, busy, pending }

class _NavSyncCloudState extends State<NavSyncCloud> {
  var _state = _Cloud.off;
  var _pending = 0;
  SyncStep? _step;
  Timer? _timer;
  final _subs = <StreamSubscription<Object?>>[];
  var _ready = false;

  @override
  void initState() {
    super.initState();
    // Erst nach dem ersten Bild an den Syncer, damit der Start nie davon abhängt.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        _subs.add(syncer.downloader.transferStream.listen((_) => _refresh()));
        _subs.add(syncer.uploader.transferStream.listen((_) => _refresh()));
        stows.username.addListener(_refresh);
        _ready = true;
      } on Object {
        // Ohne Anzeige weiterlaufen.
      }
      _timer = Timer.periodic(const Duration(seconds: 2), (_) => _refresh());
      _refresh();
    });
  }

  void _refresh() {
    if (!mounted || !_ready) return;
    var state = _Cloud.off;
    var pending = 0;
    try {
      if (stows.loggedIn) {
        pending = syncer.downloader.numPending + syncer.uploader.numPending;
        if (syncer.downloader.isRefreshing || syncer.uploader.isRefreshing) {
          state = _Cloud.busy;
        } else {
          state = pending > 0 ? _Cloud.pending : _Cloud.idle;
        }
      }
    } on Object {
      state = _Cloud.off;
    }
    final step = state == _Cloud.busy ? SyncProgress.current : null;
    if (state != _state || pending != _pending || step?.text != _step?.text) {
      setState(() {
        _state = state;
        _pending = pending;
        _step = step;
      });
    }
  }

  void _onTap() {
    if (_state == _Cloud.off || _state == _Cloud.busy) return;
    try {
      syncer.downloader.refresh();
      syncer.uploader.refresh();
    } on Object {
      // Nächster Abfragetakt zeigt den Stand.
    }
    _refresh();
  }

  @override
  void dispose() {
    _timer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    if (_ready) stows.username.removeListener(_refresh);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (icon, tip) = switch (_state) {
      _Cloud.off => (Icons.cloud_off_outlined, 'Nicht mit Nextcloud verbunden'),
      _Cloud.idle => (Icons.cloud_done_outlined, 'Abgeglichen. Tippen: jetzt abgleichen'),
      _Cloud.busy => (Icons.cloud_sync_outlined, _step?.text ?? 'Gleicht ab …'),
      _Cloud.pending => (Icons.cloud_upload_outlined, '$_pending Dateien offen. Tippen: jetzt abgleichen'),
    };
    return Tooltip(
      message: tip,
      child: InkResponse(
        onTap: _onTap,
        radius: 22,
        child: SizedBox(
          width: 40,
          height: 36,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Icon(icon, size: 22, color: _state == _Cloud.off ? widget.color.withValues(alpha: 0.5) : widget.color),
              if (_state == _Cloud.pending)
                Positioned(
                  right: 2,
                  top: 0,
                  child: Text(
                    _pending > 99 ? '99+' : '$_pending',
                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFFE0B030)),
                  ),
                ),
              if (_state == _Cloud.busy)
                SizedBox(width: 30, height: 30, child: CircularProgressIndicator(value: _step?.fraction, strokeWidth: 1.6, color: const Color(0xFFE0B030))),
            ],
          ),
        ),
      ),
    );
  }
}
