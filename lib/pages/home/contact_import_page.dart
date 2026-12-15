import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/tasks/contact_photo.dart';
import 'package:saber/data/android_contacts.dart';
import 'package:saber/data/tasks/contact_import.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

/// Überträgt Kontakte aus dem Telefonbuch (Google, Samsung, nur Gerät) nach Nextcloud.
/// Zeigt zuerst eine Vorschau; geschrieben wird erst nach Bestätigung. Im Telefonbuch wird nichts verändert.
class ContactImportPage extends StatefulWidget {
  const ContactImportPage({super.key, required this.nextcloud, this.loadAndroid, this.askPermission, this.loadBooks, this.backendFor});

  final List<DavContact> nextcloud;
  final Future<List<AndroidContact>> Function()? loadAndroid;
  final Future<bool> Function()? askPermission;
  final Future<List<DavCollection>> Function()? loadBooks;

  /// Für Tests ersetzbar.
  final ImportBackend Function(DavCollection book)? backendFor;

  @override
  State<ContactImportPage> createState() => _ContactImportPageState();
}

class _ContactImportPageState extends State<ContactImportPage> {
  var _busy = true;
  String? _error;
  List<AndroidContact> _android = const [];
  List<DavCollection> _books = const [];
  DavCollection? _book;
  final _labels = <String, String>{};
  final _counts = <String, int>{};
  final _sources = <String>{};
  List<ImportItem> _items = const [];
  var _skipped = 0;
  final _picked = <int>{};
  var _running = false;
  var _done = 0;
  ImportResult? _result;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
      _result = null;
    });
    try {
      if (!(widget.loadAndroid != null || AndroidContacts.supported)) throw StateError('Die Übertragung geht nur auf Android.');
      final ok = await (widget.askPermission ?? AndroidContacts.requestPermission)();
      if (!ok) throw StateError('Ohne Erlaubnis „Kontakte“ kann Feder das Telefonbuch nicht lesen (Android-Einstellungen → Apps → Feder → Berechtigungen).');
      _android = [for (final c in await (widget.loadAndroid ?? AndroidContacts.read)()) if (c.shownName.isNotEmpty || c.phones.isNotEmpty) c];
      _books = await (widget.loadBooks ?? () => NextcloudDav.fetchCollections(NcKind.contact))();
      if (_books.isEmpty) throw StateError('In Nextcloud wurde kein Adressbuch gefunden. Bitte zuerst Nextcloud verbinden.');
      _book ??= _books.first;
      _labels.clear();
      _counts.clear();
      for (final c in _android) {
        _labels[c.sourceKey] = AndroidContacts.label(c.type, c.account);
        _counts[c.sourceKey] = (_counts[c.sourceKey] ?? 0) + 1;
      }
      // Konten, die selbst aus Nextcloud stammen (DAVx5), liefern nichts Neues und sind vorab abgewählt.
      _sources
        ..clear()
        ..addAll([for (final k in _labels.keys) if (!k.toLowerCase().contains('davdroid')) k]);
      _plan();
    } on Object catch (e) {
      _error = '$e'.replaceFirst('Bad state: ', '');
    }
    if (mounted) setState(() => _busy = false);
  }

  void _plan() {
    final p = ContactImport.plan(widget.nextcloud, _android, sources: _sources);
    _items = p.items;
    _skipped = p.skipped;
    _picked
      ..clear()
      ..addAll([for (var i = 0; i < _items.length; i++) i]);
  }

  Future<void> _start() async {
    final chosen = [for (final i in _picked.toList()..sort()) _items[i]];
    final created = chosen.where((e) => e.kind == ImportKind.create).length;
    final ok = await showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Nach Nextcloud übertragen?'),
        content: Text('$created neu anlegen, ${chosen.length - created} ergänzen in „${_book!.name}“.\n\nDas Telefonbuch bleibt unverändert. Bereits vorhandene Angaben in Nextcloud werden nicht überschrieben.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
          FilledButton(key: const Key('import-confirm'), onPressed: () => Navigator.pop(c, true), child: const Text('Übertragen')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _running = true;
      _done = 0;
    });
    final backend = (widget.backendFor ?? RealImportBackend.new)(_book!);
    final r = await ContactImport.run(chosen, backend, onProgress: (d, t) {
      if (mounted) setState(() => _done = d);
    });
    if (!mounted) return;
    setState(() {
      _running = false;
      _result = r;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Nach Nextcloud übertragen')),
      body: _busy
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, key: const Key('import-error'))))
              : _result != null
                  ? _resultView(_result!)
                  : _planView(),
    );
  }

  Widget _resultView(ImportResult r) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('${r.created} angelegt, ${r.enriched} ergänzt${r.failed.isEmpty ? '' : ', ${r.failed.length} fehlgeschlagen'}.', key: const Key('import-result'), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          const Text('Die Kontakte erscheinen in Feder nach dem Aktualisieren der Liste. Im Telefonbuch wurde nichts verändert.'),
          for (final f in r.failed) Padding(padding: const EdgeInsets.only(top: 6), child: Text(f, style: TextStyle(color: Theme.of(context).colorScheme.error))),
          const SizedBox(height: 16),
          Align(alignment: Alignment.centerLeft, child: FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Fertig'))),
        ],
      );

  Widget _planView() {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: DropdownButtonFormField<DavCollection>(
            key: const Key('import-book'),
            initialValue: _book,
            decoration: const InputDecoration(labelText: 'Ziel-Adressbuch in Nextcloud'),
            items: [for (final b in _books) DropdownMenuItem(value: b, child: Text(b.name))],
            onChanged: (b) => setState(() => _book = b),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Wrap(
              spacing: 8,
              children: [
                for (final k in _labels.keys)
                  FilterChip(
                    key: Key('import-src-$k'),
                    label: Text('${_labels[k]} (${_counts[k]})'),
                    selected: _sources.contains(k),
                    onSelected: (v) => setState(() {
                      v ? _sources.add(k) : _sources.remove(k);
                      _plan();
                    }),
                  ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              _items.isEmpty ? 'Nichts zu übertragen: Nextcloud enthält schon alles aus den gewählten Quellen.' : '${_items.length} Vorschläge${_skipped > 0 ? ' · $_skipped Einträge ohne Namen und Nummer übersprungen' : ''}',
              key: const Key('import-summary'),
            ),
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: _items.length,
            itemBuilder: (c, i) {
              final it = _items[i];
              return CheckboxListTile(
                key: Key('import-item-$i'),
                value: _picked.contains(i),
                onChanged: _running ? null : (v) => setState(() => v == true ? _picked.add(i) : _picked.remove(i)),
                title: Text(it.name),
                subtitle: Text(it.summary),
                secondary: Icon(it.kind == ImportKind.create ? Icons.person_add_alt_1 : Icons.edit_note, color: scheme.primary),
              );
            },
          ),
        ),
        if (_running) LinearProgressIndicator(value: _picked.isEmpty ? null : _done / _picked.length),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Text('${_picked.length} gewählt'),
                const Spacer(),
                FilledButton.icon(
                  key: const Key('import-start'),
                  onPressed: _running || _picked.isEmpty ? null : _start,
                  icon: const Icon(Icons.cloud_upload_outlined),
                  label: const Text('Übertragen'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class RealImportBackend implements ImportBackend {
  RealImportBackend(this.book);
  final DavCollection book;

  @override
  String newUid() => NextcloudDav.newContactUid();

  @override
  Future<Uint8List?> photoOf(List<AndroidContact> from) async {
    for (final a in from) {
      if (!a.hasPhoto) continue;
      final raw = await AndroidContacts.photo(a.id);
      if (raw == null) continue;
      final p = await prepareContactPhoto(raw);
      if (p != null && p.length <= DavContacts.maxPhotoBytes) return p;
    }
    return null;
  }

  @override
  Future<void> create(String card) {
    final uid = RegExp(r'^UID:(.+)$', multiLine: true).firstMatch(card)!.group(1)!.trim();
    return NextcloudDav.createFromCard(book, uid, card);
  }

  @override
  Future<bool> update(DavContact c, String Function(String) transform) => NextcloudDav.transformContactCard(c, transform);
}
