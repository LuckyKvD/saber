import 'dart:io';
import 'package:saber/pages/mail/share_or_mail.dart';
import 'package:saber/components/scroll_actions.dart';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/tasks/contact_backup.dart';
import 'package:share_plus/share_plus.dart';
import 'package:saber/data/android_contacts.dart';
import 'package:saber/data/tasks/contact_sync_diff.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/pages/home/contact_dissolve_page.dart';
import 'package:saber/pages/home/contact_import_page.dart';

/// Vergleich der Kontaktquellen: Nextcloud-Adressbuch und alle Konten im Android-Telefonbuch
/// (Google, Samsung, DAVx5, nur Gerät). Diese Seite ändert nichts, sie zeigt nur, wo Kontakte
/// fehlen oder sich unterscheiden.
class ContactSyncPage extends StatefulWidget {
  const ContactSyncPage({super.key, required this.nextcloud, this.loadAndroid, this.askPermission, this.reload});

  final List<DavContact> nextcloud;

  /// Lädt die Nextcloud-Kontakte neu (für „Google/Samsung auflösen“).
  final Future<List<DavContact>> Function()? reload;

  /// Liest die Android-Kontakte (für Tests ersetzbar).
  final Future<List<AndroidContact>> Function()? loadAndroid;

  /// Fragt die Erlaubnis ab (für Tests ersetzbar).
  final Future<bool> Function()? askPermission;

  @override
  State<ContactSyncPage> createState() => _ContactSyncPageState();
}

enum _View { diff, missing, same, all }

class _ContactSyncPageState extends State<ContactSyncPage> {
  var _busy = true;
  String? _error;
  List<AndroidContact> _android = const [];
  final _labels = <String, String>{SyncSource.nextcloud: 'Nextcloud'};
  final _counts = <String, int>{};
  final _chosen = <String>{};
  List<SyncRow>? _rows;
  var _view = _View.diff;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  /// Schreibt alle Android-Kontakte (mit Fotos) in eine .vcf-Datei und öffnet das Teilen-Menü.
  Future<void> _backup() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      final text = await ContactBackup.build(_android, photoOf: (c) => AndroidContacts.photo(c.id));
      final dir = await getTemporaryDirectory();
      await ContactBackup.cleanOld(dir);
      final file = File('${dir.path}/${ContactBackup.fileName(DateTime.now())}');
      await file.writeAsString(text);
      await shareOrMail(context, ShareParams(files: [XFile(file.path)]));
    } on Object catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Sicherung fehlgeschlagen: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (!(widget.loadAndroid != null || AndroidContacts.supported)) {
        throw StateError('Der Abgleich mit dem Telefonbuch geht nur auf Android.');
      }
      final ok = await (widget.askPermission ?? AndroidContacts.requestPermission)();
      if (!ok) throw StateError('Ohne Erlaubnis „Kontakte“ kann Feder das Telefonbuch nicht lesen. Die Erlaubnis lässt sich in den Android-Einstellungen unter Apps → Feder → Berechtigungen erteilen.');
      final list = await (widget.loadAndroid ?? AndroidContacts.read)();
      _android = [for (final c in list) if (c.shownName.isNotEmpty) c];
      _labels
        ..clear()
        ..[SyncSource.nextcloud] = 'Nextcloud';
      _counts
        ..clear()
        ..[SyncSource.nextcloud] = widget.nextcloud.length;
      for (final c in _android) {
        _labels[c.sourceKey] = AndroidContacts.label(c.type, c.account);
        _counts[c.sourceKey] = (_counts[c.sourceKey] ?? 0) + 1;
      }
      _chosen
        ..clear()
        ..addAll(_labels.keys);
      _compare();
    } on Object catch (e) {
      _error = '$e'.replaceFirst('Bad state: ', '');
    }
    if (mounted) setState(() => _busy = false);
  }

  void _compare() {
    final all = [
      for (final c in widget.nextcloud) ContactSyncDiff.fromDav(c),
      for (final c in _android) ContactSyncDiff.fromAndroid(c),
    ];
    _rows = ContactSyncDiff.compare(all, [for (final k in _labels.keys) if (_chosen.contains(k)) k], labels: _labels);
  }

  List<SyncRow> get _shown {
    final r = _rows ?? const <SyncRow>[];
    return switch (_view) {
      _View.diff => [for (final x in r) if (!x.inSync) x],
      _View.missing => [for (final x in r) if (x.missingSomewhere) x],
      _View.same => [for (final x in r) if (x.inSync) x],
      _View.all => r,
    };
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows ?? const <SyncRow>[];
    final same = rows.where((r) => r.inSync).length;
    final missing = rows.where((r) => r.missingSomewhere).length;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Kontakte abgleichen'),
        actions: [ScrollActions(children: [
          IconButton(
            key: const Key('sync-import'),
            tooltip: 'Nach Nextcloud übertragen',
            icon: const Icon(Icons.cloud_upload_outlined),
            onPressed: _busy ? null : () => Navigator.of(context).push(MaterialPageRoute<bool>(builder: (_) => ContactImportPage(nextcloud: widget.nextcloud, loadAndroid: widget.loadAndroid, askPermission: widget.askPermission))),
          ),
          IconButton(
            key: const Key('sync-cleanup'),
            tooltip: 'Google/Samsung-Kontakte auflösen',
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: _busy || _android.isEmpty ? null : () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ContactDissolvePage(nextcloud: widget.nextcloud, android: _android, reload: widget.reload))).then((_) => _load()),
          ),
          IconButton(
            key: const Key('sync-backup'),
            tooltip: 'Telefonbuch als vCard-Datei sichern',
            icon: const Icon(Icons.save_alt),
            onPressed: _busy || _android.isEmpty ? null : _backup,
          ),
          IconButton(key: const Key('sync-reload'), tooltip: 'Neu lesen', icon: const Icon(Icons.refresh), onPressed: _busy ? null : _load),
        ])],
        bottom: _busy ? const PreferredSize(preferredSize: Size.fromHeight(3), child: LinearProgressIndicator(minHeight: 3)) : null,
      ),
      body: _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, key: const Key('sync-error'), textAlign: TextAlign.center)))
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Diese Seite ändert nichts. Löschen gibt es nur über „Google/Samsung auflösen“, mit Sicherung.', style: Theme.of(context).textTheme.bodySmall),
                  ),
                ),
                SizedBox(
                  height: 48,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    children: [
                      for (final e in _labels.entries)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
                          child: FilterChip(
                            key: Key('sync-src-${e.key}'),
                            label: Text('${e.value} (${_counts[e.key] ?? 0})'),
                            selected: _chosen.contains(e.key),
                            onSelected: (v) => setState(() {
                              v ? _chosen.add(e.key) : _chosen.remove(e.key);
                              _compare();
                            }),
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text('${rows.length} Personen · $same überall gleich · ${rows.length - same} abweichend · $missing fehlen irgendwo', key: const Key('sync-summary')),
                  ),
                ),
                SizedBox(
                  height: 48,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    children: [
                      for (final v in _View.values)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
                          child: ChoiceChip(
                            key: Key('sync-view-${v.name}'),
                            label: Text(switch (v) {
                              _View.diff => 'Abweichend',
                              _View.missing => 'Fehlt irgendwo',
                              _View.same => 'Gleich',
                              _View.all => 'Alle',
                            }),
                            selected: _view == v,
                            onSelected: (_) => setState(() => _view = v),
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: _shown.isEmpty
                      ? Center(child: Text(_busy ? 'Lädt …' : 'Keine Einträge in dieser Ansicht.'))
                      : ListView.builder(
                          key: const Key('sync-list'),
                          itemCount: _shown.length,
                          itemBuilder: (_, i) => _row(_shown[i]),
                        ),
                ),
              ],
            ),
    );
  }

  Widget _row(SyncRow r) => ExpansionTile(
    leading: Icon(r.inSync ? Icons.check_circle_outline : Icons.compare_arrows, color: r.inSync ? Colors.green : Theme.of(context).colorScheme.error),
    title: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis),
    subtitle: Text(r.inSync ? 'Überall gleich (${r.sources.length} Quellen)' : r.diffs.join(' · '), maxLines: 2, overflow: TextOverflow.ellipsis),
    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
    expandedCrossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final i in r.items)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(
            [
              _labels[i.source] ?? i.source,
              if (i.name.trim().isNotEmpty) i.name,
              if (i.phones.isNotEmpty) i.phones.join(', '),
              if (i.emails.isNotEmpty) i.emails.join(', '),
              if (i.groups.isNotEmpty) 'Gruppen: ${i.groups.join(', ')}',
              if (i.hasPhoto) 'mit Foto',
            ].join('\n'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
    ],
  );
}
