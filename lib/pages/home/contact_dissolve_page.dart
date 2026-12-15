import 'package:saber/components/theming/feder_context_menu.dart';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/android_contacts.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tasks/contact_backup.dart';
import 'package:saber/data/tasks/contact_cleanup.dart';
import 'package:saber/data/tasks/contact_import.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/pages/home/contact_import_page.dart';
import 'package:share_plus/share_plus.dart';

/// Google- und Samsung-Konten auflösen, in einem Ablauf:
/// Konten ankreuzen, ein Knopf. Feder sichert das Telefonbuch, überträgt Fehlendes nach Nextcloud,
/// prüft das Ergebnis und löscht erst nach Bestätigung, und nur, was sicher in Nextcloud liegt.
///
/// Es ist vorab nichts angekreuzt. Konten, die du nicht ankreuzt (z. B. von der Familie auf dem
/// Tablet), bleiben unberührt. Nextcloud (DAVx5) und „nur Gerät“ werden nie angeboten.
class ContactDissolvePage extends StatefulWidget {
  const ContactDissolvePage({
    super.key,
    required this.nextcloud,
    required this.android,
    this.reload,
    this.deleteContacts,
    this.backup,
    this.loadBooks,
    this.backendFor,
  });

  final List<DavContact> nextcloud;
  final List<AndroidContact> android;

  /// Lädt die Nextcloud-Kontakte neu (nach der Übertragung). Standard: [nextcloud] bleibt.
  final Future<List<DavContact>> Function()? reload;

  /// Für Tests ersetzbar. Standard: Android-Brücke.
  final Future<int> Function(List<int> ids, String type, String account)? deleteContacts;

  /// Für Tests ersetzbar. Standard: vCard-Datei erzeugen und teilen. `true` = gesichert.
  final Future<bool> Function(List<AndroidContact> all)? backup;
  final Future<List<DavCollection>> Function()? loadBooks;
  final ImportBackend Function(DavCollection book)? backendFor;

  @override
  State<ContactDissolvePage> createState() => _ContactDissolvePageState();
}

class _ContactDissolvePageState extends State<ContactDissolvePage> {
  late List<AndroidContact> _android = widget.android;
  late List<DavContact> _nextcloud = widget.nextcloud;
  late List<CleanupGroup> _groups = ContactCleanup.plan(_android, _nextcloud);
  final _chosen = <String>{};
  var _busy = false;
  String _status = '';
  String? _result;

  String _key(CleanupGroup g) => '${g.type}|${g.account}';

  Future<bool> _defaultBackup(List<AndroidContact> all) async {
    final text = await ContactBackup.build(all, photoOf: (c) => AndroidContacts.photo(c.id));
    final dir = await getTemporaryDirectory();
    await ContactBackup.cleanOld(dir);
    final file = File('${dir.path}/${ContactBackup.fileName(DateTime.now())}');
    await file.writeAsString(text);
    final r = await SharePlus.instance.share(ShareParams(files: [XFile(file.path)]));
    return r.status != ShareResultStatus.dismissed;
  }

  Future<void> _run() async {
    final messenger = ScaffoldMessenger.of(context);
    final picked = [for (final g in _groups) if (_chosen.contains(_key(g))) g];
    if (picked.isEmpty) return;
    setState(() {
      _busy = true;
      _result = null;
    });
    try {
      // 1. Sicherung des ganzen Telefonbuchs.
      setState(() => _status = '1/4 Sicherung: Datei speichern oder teilen …');
      final saved = await (widget.backup ?? _defaultBackup)(_android);
      if (!saved) {
        _result = 'Abgebrochen: Ohne Sicherung wird nichts übertragen und nichts gelöscht.';
        return;
      }

      // 2. Fehlendes nach Nextcloud übertragen.
      setState(() => _status = '2/4 Übertragung nach Nextcloud …');
      final plan = ContactImport.plan(_nextcloud, _android, sources: {for (final g in picked) _key(g)});
      var created = 0, enriched = 0;
      final failed = <String>[];
      if (plan.items.isNotEmpty) {
        final books = await (widget.loadBooks ?? () => NextcloudDav.fetchCollections(NcKind.contact))();
        if (books.isEmpty) throw StateError('In Nextcloud wurde kein Adressbuch gefunden.');
        String last;
        try {
          last = stows.contactLastBook.value;
        } on Object {
          last = '';
        }
        final book = books.firstWhere((b) => b.url.toString() == last, orElse: () => books.first);
        final r = await ContactImport.run(plan.items, (widget.backendFor ?? RealImportBackend.new)(book), onProgress: (d, t) {
          if (mounted) setState(() => _status = '2/4 Übertragung nach Nextcloud … $d von $t');
        });
        created = r.created;
        enriched = r.enriched;
        failed.addAll(r.failed);
      }

      // 3. Nextcloud neu lesen und prüfen, was wirklich dort liegt.
      setState(() => _status = '3/4 Prüfen …');
      if (widget.reload != null) _nextcloud = await widget.reload!();
      final after = ContactCleanup.plan(_android, _nextcloud);
      final safe = [for (final g in after) if (_chosen.contains(_key(g))) g];
      final toDelete = safe.fold<int>(0, (n, g) => n + g.covered.length);
      final stays = safe.fold<int>(0, (n, g) => n + g.partial.length + g.missing.length);
      setState(() => _groups = after);
      if (toDelete == 0) {
        _result = 'Übertragen: $created neu, $enriched ergänzt. Es gibt nichts, was sicher gelöscht werden kann.${stays > 0 ? ' $stays Kontakte sind nicht vollständig in Nextcloud und bleiben.' : ''}';
        return;
      }

      // 4. Bestätigen und löschen.
      setState(() => _status = '4/4 Löschen …');
      if (!mounted) return;
      final ok = await _confirm(safe, toDelete, stays, failed.length);
      if (ok != true) {
        _result = 'Nichts gelöscht. Übertragen wurde: $created neu, $enriched ergänzt.';
        return;
      }
      var gone = 0;
      for (final g in safe) {
        if (g.covered.isEmpty) continue;
        final ids = [for (final c in g.covered) c.id];
        gone += await (widget.deleteContacts ?? (i, t, a) => AndroidContacts.delete(i, type: t, account: a))(ids, g.type, g.account);
        final goneSet = ids.toSet();
        _android = [for (final c in _android) if (!goneSet.contains(c.id)) c];
      }
      _groups = ContactCleanup.plan(_android, _nextcloud);
      _chosen.removeWhere((k) => !_groups.any((g) => _key(g) == k));
      _result = 'Fertig: $created neu und $enriched ergänzt in Nextcloud, $gone Kontakte gelöscht.${stays > 0 ? ' $stays blieben, weil sie nicht vollständig in Nextcloud liegen.' : ''}${failed.isEmpty ? '' : ' ${failed.length} konnten nicht übertragen werden.'}';
    } on Object catch (e) {
      final nowrite = '$e'.contains('nowrite');
      _result = nowrite
          ? 'Feder braucht die Erlaubnis „Kontakte ändern“ (Android-Einstellungen → Apps → Feder → Berechtigungen). Es wurde nichts gelöscht.'
          : 'Abgebrochen: $e'.replaceFirst('Bad state: ', '');
      messenger.hideCurrentSnackBar();
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _status = '';
        });
      }
    }
  }

  Future<bool?> _confirm(List<CleanupGroup> safe, int n, int stays, int failed) {
    final text = TextEditingController();
    return showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('$n Kontakte löschen?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final g in safe) if (g.covered.isNotEmpty) Text('• ${g.label}: ${g.covered.length}', style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              const Text('Sie liegen mit allen Nummern, E-Mails, Geburtstag, Adresse und Foto in Nextcloud. Eine vCard-Sicherung wurde erstellt.'),
              if (stays > 0) Padding(padding: const EdgeInsets.only(top: 6), child: Text('$stays weitere sind nicht vollständig in Nextcloud und bleiben stehen.')),
              const SizedBox(height: 6),
              const Text('Bei einem Google-Konto verschwinden sie auch online und auf anderen Geräten.'),
              const SizedBox(height: 12),
              TextField(contextMenuBuilder: federContextMenu, key: const Key('cleanup-confirm'), controller: text, decoration: const InputDecoration(labelText: 'Zur Bestätigung LÖSCHEN tippen'), onChanged: (_) => setD(() {})),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
            FilledButton(
              key: const Key('cleanup-do'),
              style: FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error),
              onPressed: const {'LÖSCHEN', 'LOESCHEN'}.contains(text.text.trim().toUpperCase()) ? () => Navigator.pop(ctx, true) : null,
              child: const Text('Löschen'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final picked = [for (final g in _groups) if (_chosen.contains(_key(g))) g];
    final sum = picked.fold<int>(0, (n, g) => n + g.total);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Google/Samsung auflösen'),
        bottom: _busy ? const PreferredSize(preferredSize: Size.fromHeight(3), child: LinearProgressIndicator(minHeight: 3)) : null,
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Text('Welche Konten sollen aufgelöst werden?', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          const Text('Nur deine eigenen ankreuzen. Nicht angekreuzte Konten, etwa von deiner Familie auf diesem Tablet, bleiben unberührt. Nextcloud und „nur Gerät“ sind hier nie dabei.'),
          const SizedBox(height: 8),
          if (_groups.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('Keine Google- oder Samsung-Kontakte mehr im Telefonbuch.', key: Key('cleanup-empty'), textAlign: TextAlign.center)),
          for (final g in _groups)
            Card(
              child: CheckboxListTile(
                key: Key('cleanup-acc-${_key(g)}'),
                value: _chosen.contains(_key(g)),
                onChanged: _busy ? null : (v) => setState(() => v == true ? _chosen.add(_key(g)) : _chosen.remove(_key(g))),
                title: Text(g.label),
                subtitle: Text('${g.total} Kontakte · ${g.covered.length} schon vollständig in Nextcloud'),
              ),
            ),
          const SizedBox(height: 8),
          FilledButton.icon(
            key: const Key('cleanup-run'),
            icon: const Icon(Icons.auto_fix_high),
            label: Text(picked.isEmpty ? 'Konto ankreuzen' : 'Sichern, übertragen, löschen ($sum Kontakte)'),
            onPressed: _busy || picked.isEmpty ? null : _run,
          ),
          if (picked.isNotEmpty && !_busy && _result == null)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Ablauf: 1. Telefonbuch als vCard-Datei sichern. 2. Was in Nextcloud fehlt (auch Geburtstag und Adresse), dorthin übertragen. 3. Prüfen. 4. Nach deiner Bestätigung nur löschen, was sicher in Nextcloud liegt.'),
            ),
          if (_status.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_status, key: const Key('cleanup-status'))),
          if (_result != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_result!, key: const Key('cleanup-result'))),
        ],
      ),
    );
  }
}
