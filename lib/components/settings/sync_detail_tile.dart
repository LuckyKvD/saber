import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/nextcloud/saber_syncer.dart';
import 'package:saber/data/nextcloud/sync_progress.dart';
import 'package:saber/data/prefs.dart';

/// Einstellungen: ausführliche Sync-Anzeige (Stand, offene Dateien, Probleme).
class SyncDetailTile extends StatefulWidget {
  const SyncDetailTile({super.key});

  @override
  State<SyncDetailTile> createState() => _SyncDetailTileState();
}

class _SyncDetailTileState extends State<SyncDetailTile> {
  final _subs = <StreamSubscription<Object?>>[];
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    void refresh([Object? _]) {
      if (mounted) setState(() {});
    }

    _subs.add(syncer.downloader.queueStream.listen(refresh));
    _subs.add(syncer.uploader.queueStream.listen(refresh));
    _subs.add(syncer.downloader.transferStream.listen(refresh));
    _subs.add(syncer.uploader.transferStream.listen(refresh));
    // „Prüft …“ hat keinen eigenen Strom, deshalb kurz nachsehen.
    _timer = Timer.periodic(const Duration(seconds: 2), refresh);
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _timer?.cancel();
    super.dispose();
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String _when(DateTime t) {
    if (t.millisecondsSinceEpoch <= 0) return 'noch nie in dieser Installation';
    final now = DateTime.now();
    final hm = '${_two(t.hour)}:${_two(t.minute)}';
    if (t.year == now.year && t.month == now.month && t.day == now.day) return 'heute $hm Uhr';
    return '${_two(t.day)}.${_two(t.month)}.${t.year} $hm Uhr';
  }

  List<Widget> _fileList(String title, Iterable<SaberSyncFile> files) {
    final names = [for (final f in files) f.relativeLocalPath];
    if (names.isEmpty) return const [];
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(72, 8, 16, 0),
        child: Text('$title (${names.length})', style: Theme.of(context).textTheme.labelLarge),
      ),
      for (final n in names.take(8))
        Padding(
          padding: const EdgeInsets.fromLTRB(72, 0, 16, 0),
          child: Text(n, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
        ),
      if (names.length > 8)
        Padding(
          padding: const EdgeInsets.fromLTRB(72, 0, 16, 0),
          child: Text('… und ${names.length - 8} weitere', style: Theme.of(context).textTheme.bodySmall),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final loggedIn = stows.loggedIn;
    final up = syncer.uploader.numPending;
    final down = syncer.downloader.numPending;
    final busy = syncer.uploader.isRefreshing || syncer.downloader.isRefreshing;
    final corrupt = stows.fileSyncCorruptFiles.value.length;
    final deletes = stows.fileSyncPendingDeletes.value.length;

    final step = SyncProgress.current;
    final failedUp = SyncProgress.failedUploads.length;
    final failedDown = SyncProgress.failedDownloads.length;
    final problem = SyncProgress.problem;

    final String status;
    if (!loggedIn) {
      status = 'Nicht angemeldet';
    } else if (busy) {
      status = step == null ? 'Prüft den Server …' : step.text;
    } else if (problem != null) {
      status = problem;
    } else if (up + down == 0 && failedUp + failedDown == 0) {
      status = 'Alles abgeglichen';
    } else {
      status = '$up hochzuladen, $down herunterzuladen'
          '${failedUp + failedDown > 0 ? ', ${failedUp + failedDown} fehlgeschlagen' : ''}';
    }

    return ExpansionTile(
      leading: Icon(
        !loggedIn ? Icons.cloud_off : (busy || up + down > 0 ? Icons.sync : Icons.cloud_done),
      ),
      title: const Text('Synchronisation – Details'),
      subtitle: Text(status),
      childrenPadding: const EdgeInsets.only(bottom: 8),
      children: [
        if (loggedIn && busy)
          Padding(
            key: const Key('sync-progress'),
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: LinearProgressIndicator(value: step?.fraction),
          ),
        if (failedUp + failedDown > 0)
          ListTile(
            dense: true,
            title: const Text('Fehlgeschlagen'),
            subtitle: Text('Hochladen: $failedUp · Herunterladen: $failedDown. Feder versucht es von selbst erneut.'),
          ),
        ListTile(
          dense: true,
          title: const Text('Konto'),
          subtitle: Text(loggedIn ? stows.username.value : 'Nicht angemeldet (anmelden unter „Konto und Synchronisierung“)'),
        ),
        ListTile(
          dense: true,
          title: const Text('Letzte Übertragung'),
          subtitle: Text(_when(stows.lastSyncAt.value)),
        ),
        ListTile(
          dense: true,
          title: const Text('Offen'),
          subtitle: Text('Hochladen: $up · Herunterladen: $down'),
        ),
        if (deletes > 0)
          ListTile(
            dense: true,
            title: const Text('Löschungen ausstehend'),
            subtitle: Text('$deletes Datei(en) wurden lokal gelöscht, der Server weiß es noch nicht.'),
          ),
        if (corrupt > 0)
          ListTile(
            dense: true,
            title: const Text('Defekte Dateien auf dem Server'),
            subtitle: Text('$corrupt Datei(en) sind auf dem Server beschädigt und werden übersprungen.'),
          ),
        ..._fileList('Wartet auf Upload', syncer.uploader.pending),
        ..._fileList('Wartet auf Download', syncer.downloader.pending),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonalIcon(
              icon: const Icon(Icons.sync),
              label: const Text('Jetzt abgleichen'),
              onPressed: loggedIn && !busy
                  ? () {
                      syncer.downloader.refresh();
                      syncer.uploader.refresh();
                      setState(() {});
                    }
                  : null,
            ),
          ),
        ),
      ],
    );
  }
}
