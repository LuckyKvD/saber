import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/android_contacts.dart';
import 'package:saber/data/tasks/contact_backup.dart';
import 'package:saber/data/tasks/contact_cleanup.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:share_plus/share_plus.dart';

/// Google- und Samsung-Kontakte endgültig auflösen, nachdem sie in Nextcloud liegen.
///
/// Schutz: nur Konten vom Typ Google/Samsung, jedes Konto einzeln, erst nach einer
/// vCard-Sicherung, mit Tipp-Bestätigung. Nextcloud (DAVx5) und „nur Gerät“ tauchen hier nicht auf.
class ContactDissolvePage extends StatefulWidget {
  const ContactDissolvePage({super.key, required this.nextcloud, required this.android, this.deleteContacts, this.backup});

  final List<DavContact> nextcloud;
  final List<AndroidContact> android;

  /// Für Tests ersetzbar. Standard: Android-Brücke.
  final Future<int> Function(List<int> ids, String type, String account)? deleteContacts;

  /// Für Tests ersetzbar. Standard: vCard-Datei erzeugen und teilen. `true` = gesichert.
  final Future<bool> Function(List<AndroidContact> all)? backup;

  @override
  State<ContactDissolvePage> createState() => _ContactDissolvePageState();
}

class _ContactDissolvePageState extends State<ContactDissolvePage> {
  late List<AndroidContact> _android = widget.android;
  late List<CleanupGroup> _groups = ContactCleanup.plan(_android, widget.nextcloud);
  var _backedUp = false;
  var _busy = false;

  Future<bool> _defaultBackup(List<AndroidContact> all) async {
    final text = await ContactBackup.build(all, photoOf: (c) => AndroidContacts.photo(c.id));
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/${ContactBackup.fileName(DateTime.now())}');
    await file.writeAsString(text);
    final r = await SharePlus.instance.share(ShareParams(files: [XFile(file.path)]));
    return r.status != ShareResultStatus.dismissed;
  }

  Future<void> _backup() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      final ok = await (widget.backup ?? _defaultBackup)(_android);
      if (mounted) setState(() => _backedUp = ok);
      if (!ok) messenger.showSnackBar(const SnackBar(content: Text('Sicherung nicht abgeschlossen. Ohne Sicherung gibt es kein Löschen.')));
    } on Object catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Sicherung fehlgeschlagen: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(CleanupGroup g, List<AndroidContact> list, {required bool includeUnsafe}) async {
    if (list.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    final ok = await _confirm(g, list.length, includeUnsafe);
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final ids = [for (final c in list) c.id];
      final n = await (widget.deleteContacts ?? (i, t, a) => AndroidContacts.delete(i, type: t, account: a))(ids, g.type, g.account);
      final gone = ids.toSet();
      _android = [for (final c in _android) if (!gone.contains(c.id)) c];
      _groups = ContactCleanup.plan(_android, widget.nextcloud);
      messenger.showSnackBar(SnackBar(content: Text('$n Kontakte aus „${g.label}“ gelöscht.')));
    } on Object catch (e) {
      final nowrite = '$e'.contains('nowrite');
      messenger.showSnackBar(SnackBar(content: Text(nowrite ? 'Dafür braucht Feder die Erlaubnis „Kontakte ändern“ (Android-Einstellungen → Apps → Feder → Berechtigungen).' : 'Löschen fehlgeschlagen: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool?> _confirm(CleanupGroup g, int n, bool includeUnsafe) {
    final text = TextEditingController();
    return showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('$n Kontakte löschen?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Konto: ${g.label}', style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text(
                includeUnsafe
                    ? 'Achtung: Darin sind Kontakte, die in Nextcloud fehlen oder dort unvollständig sind. Deren Daten gibt es danach nur noch in deiner vCard-Sicherung.'
                    : 'Diese Kontakte sind mit allen Nummern, E-Mail-Adressen und Foto in Nextcloud vorhanden.',
              ),
              const SizedBox(height: 8),
              const Text('Bei einem Google-Konto verschwinden sie auch online und auf anderen Geräten. Das lässt sich in Feder nicht rückgängig machen.'),
              const SizedBox(height: 12),
              TextField(key: const Key('cleanup-confirm'), controller: text, decoration: const InputDecoration(labelText: 'Zur Bestätigung LÖSCHEN tippen'), onChanged: (_) => setD(() {})),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
            FilledButton(
              key: const Key('cleanup-do'),
              style: FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error),
              onPressed: text.text.trim().toUpperCase() == 'LÖSCHEN' || text.text.trim().toUpperCase() == 'LOESCHEN' ? () => Navigator.pop(ctx, true) : null,
              child: const Text('Löschen'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Google/Samsung auflösen'),
        bottom: _busy ? const PreferredSize(preferredSize: Size.fromHeight(3), child: LinearProgressIndicator(minHeight: 3)) : null,
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Card(
            child: ListTile(
              leading: Icon(_backedUp ? Icons.check_circle : Icons.save_alt, color: _backedUp ? Colors.green : null),
              title: Text(_backedUp ? 'Sicherung erstellt' : 'Schritt 1: Telefonbuch sichern'),
              subtitle: const Text('Eine vCard-Datei mit allen Kontakten und Fotos, z. B. in Nextcloud oder auf den PC teilen. Erst danach lässt sich löschen.'),
              trailing: FilledButton.tonal(key: const Key('cleanup-backup'), onPressed: _busy ? null : _backup, child: Text(_backedUp ? 'Nochmal' : 'Sichern')),
            ),
          ),
          const SizedBox(height: 8),
          if (_groups.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('Keine Google- oder Samsung-Kontakte mehr im Telefonbuch.', key: Key('cleanup-empty'), textAlign: TextAlign.center)),
          for (final g in _groups)
            Card(
              key: Key('cleanup-${g.type}|${g.account}'),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(g.label, style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 4),
                    Text('${g.total} Kontakte · ${g.covered.length} vollständig in Nextcloud · ${g.partial.length} unvollständig · ${g.missing.length} fehlen in Nextcloud'),
                    if (g.partial.isNotEmpty || g.missing.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        [for (final c in [...g.partial, ...g.missing].take(8)) c.shownName].join(', ') + (g.partial.length + g.missing.length > 8 ? ' …' : ''),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton(
                          key: Key('cleanup-safe-${g.type}|${g.account}'),
                          onPressed: _busy || !_backedUp || g.covered.isEmpty ? null : () => _delete(g, g.covered, includeUnsafe: false),
                          child: Text('${g.covered.length} vollständige löschen'),
                        ),
                        if (g.partial.isNotEmpty || g.missing.isNotEmpty)
                          OutlinedButton(
                            key: Key('cleanup-all-${g.type}|${g.account}'),
                            style: OutlinedButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                            onPressed: _busy || !_backedUp ? null : () => _delete(g, g.all, includeUnsafe: true),
                            child: Text('Alle ${g.total} löschen'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
