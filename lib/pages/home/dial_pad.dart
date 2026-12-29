import 'dart:async';

import 'package:saber/pages/mail/share_or_mail.dart';
import 'package:saber/components/dock/feder_dock.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:share_plus/share_plus.dart';

import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/tasks/contact_avatar.dart';
import 'package:saber/data/tasks/contact_search.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/components/tasks/contact_actions.dart';
import 'package:saber/data/call_list.dart';
import 'package:saber/data/call_log.dart';
import 'package:saber/data/call_notes.dart';
import 'package:saber/data/phone.dart';
import 'package:saber/data/phone_state.dart';

/// Nur Ziffern und Wählzeichen einer Nummer (für den Vergleich).
String dialDigits(String s) => s.replaceAll(RegExp(r'[^0-9*#+]'), '');

/// Kontakte, deren Nummer die eingetippten Ziffern enthält (ohne Leerzeichen und Striche).
/// Mit [name] zusätzlich Treffer in allen Feldern des Kontakts. Höchstens [limit] Treffer.
List<DavContact> matchContacts(List<DavContact> all, {String digits = '', String name = '', int limit = 50}) {
  final d = dialDigits(digits);
  final q = name.trim().toLowerCase();
  final out = <DavContact>[];
  for (final c in all) {
    final byName = q.isNotEmpty && ContactSearch.matches(c, q);
    final byNumber = d.isNotEmpty && c.phones.any((p) => dialDigits(p.number).contains(d));
    if ((q.isEmpty && d.isEmpty) || byName || byNumber) out.add(c);
    if (out.length >= limit) break;
  }
  return out;
}

/// Neue Kontaktlisten nach Anlegen, Ändern oder Löschen (Rückgabe der Aktionen unten).
typedef ContactLists = ({List<DavContact> all, List<DavContact> favs});

/// Wähltastatur mit Kontaktvorschlägen und Kontaktsuche.
/// Anrufen übergibt die Nummer an das Telefon von Android.
Future<void> showDialPad(
  BuildContext context, {
  required List<DavContact> contacts,
  List<DavContact> favorites = const [],
  required Future<void> Function(String number) onCallNumber,
  required Future<void> Function(DavContact contact) onCallContact,
  Future<Object?> Function(String number)? onSaveNumber,
  Future<Object?> Function()? onNewContact,
  Future<Object?> Function(DavContact contact)? onEditContact,
  Future<Object?> Function(DavContact contact)? onDeleteContact,
  ValueListenable<List<DavContact>>? liveContacts,
}) {
  return showModalBottomSheet<void>(useRootNavigator: false, 
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) {
      DockToggle.mark('dial', c);
      return _DialPad(contacts: contacts, favorites: favorites, onCallNumber: onCallNumber, onCallContact: onCallContact, onSaveNumber: onSaveNumber, onNewContact: onNewContact, onEditContact: onEditContact, onDeleteContact: onDeleteContact, liveContacts: liveContacts);
    },
  );
}

class _DialPad extends StatefulWidget {
  const _DialPad({required this.contacts, this.favorites = const [], required this.onCallNumber, required this.onCallContact, this.onSaveNumber, this.onNewContact, this.onEditContact, this.onDeleteContact, this.liveContacts});

  /// Kontaktliste, die nach dem Öffnen nachgeladen wird (die Tastatur wartet nicht darauf).
  final ValueListenable<List<DavContact>>? liveContacts;
  final List<DavContact> contacts;
  final List<DavContact> favorites;
  final Future<void> Function(String number) onCallNumber;
  final Future<void> Function(DavContact contact) onCallContact;
  final Future<Object?> Function(String number)? onSaveNumber;
  final Future<Object?> Function()? onNewContact;
  final Future<Object?> Function(DavContact contact)? onEditContact;
  final Future<Object?> Function(DavContact contact)? onDeleteContact;

  @override
  State<_DialPad> createState() => _DialPadState();
}

class _DialPadState extends State<_DialPad> {
  var _number = '';
  var _searchMode = false;
  var _favMode = false;
  var _logMode = false;
  var _logMissedOnly = false;
  var _logDenied = false;
  List<CallEntry>? _log;
  Map<String, String> _nameIndex = const {};
  List<PhoneSim> _sims = const [];
  String? _sim = Phone.savedSim();
  final _search = TextEditingController();
  final _phone = PhoneState.instance;
  late List<DavContact> _contacts = widget.contacts;
  late List<DavContact> _favorites = widget.favorites;

  void _take(Object? r) {
    if (r is ContactLists && mounted) {
      setState(() {
        _contacts = r.all;
        _favorites = r.favs;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    widget.liveContacts?.addListener(_liveChanged);
    _phone.addListener(_phoneChanged);
    _phone.start(ask: true);
    Phone.hideNextNumber = false;
    _liveChanged();
    unawaited(_loadSims());
  }

  Future<void> _loadSims() async {
    final l = await Phone.sims();
    if (!mounted) return;
    setState(() {
      _sims = l;
      // Eine gemerkte SIM, die es nicht mehr gibt, zählt nicht.
      if (_sim != null && !l.any((x) => x.id == _sim)) _sim = null;
    });
  }

  void _pickSim(String? id) {
    setState(() => _sim = id);
    Phone.saveSim(id);
  }

  Future<void> _openLog() async {
    setState(() => _logMode = true);
    var ok = await CallLogReader.hasPermission();
    if (!ok) ok = await CallLogReader.request();
    if (!mounted) return;
    if (!ok) {
      setState(() => _logDenied = true);
      return;
    }
    try {
      final l = await CallLogReader.recent(limit: 300);
      if (!mounted) return;
      setState(() {
        _logDenied = false;
        _nameIndex = buildNameIndex([for (final c in _contacts) (name: c.name, numbers: [for (final p in c.phones) p.number])]);
        _log = l;
      });
    } on Object {
      if (mounted) setState(() => _log = const []);
    }
  }

  void _liveChanged() {
    final l = widget.liveContacts?.value;
    if (mounted && l != null) {
      setState(() {
        _contacts = l;
        // Favoriten, die erst nach dem Öffnen geladen wurden, kommen dazu (in Nextcloud als Favorit markierte).
        final have = {for (final f in _favorites) f.uid};
        _favorites = [..._favorites, for (final c in l) if (c.markedFavorite && have.add(c.uid)) c];
      });
    }
  }

  void _phoneChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.liveContacts?.removeListener(_liveChanged);
    _phone.removeListener(_phoneChanged);
    _search.dispose();
    super.dispose();
  }

  void _add(String c) => setState(() => _number += c);

  void _back() {
    if (_number.isNotEmpty) setState(() => _number = _number.substring(0, _number.length - 1));
  }

  /// Schmale Bildschirme (Smartphone): kleinere Tasten und Schrift.
  bool get _compact => MediaQuery.sizeOf(context).width < 600;

  Widget _key(String label, {String? sub}) => Expanded(
    child: Padding(
      padding: EdgeInsets.all(_compact ? 2 : 3),
      child: FilledButton.tonal(
        key: Key('dial-$label'),
        style: FilledButton.styleFrom(
          padding: EdgeInsets.symmetric(vertical: _compact ? 3 : 10),
          minimumSize: Size(0, _compact ? 46 : 56),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(_compact ? 14 : 28)),
        ),
        onPressed: () => _add(label),
        onLongPress: label == '0' ? () => _add('+') : null,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: TextStyle(fontSize: _compact ? 20 : 24, height: 1.1)),
            Text(sub ?? ' ', style: TextStyle(fontSize: _compact ? 9 : 10, height: 1.1)),
          ],
        ),
      ),
    ),
  );

  Widget _row(List<(String, String?)> keys) => Row(children: [for (final k in keys) _key(k.$1, sub: k.$2)]);

  Widget _contactTile(DavContact c) => ListTile(
    dense: true,
    leading: ContactAvatar(c),
    title: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis),
    subtitle: Text(c.phones.isEmpty ? 'Keine Rufnummer' : c.phones.map((p) => p.number).join('  ·  '), maxLines: 1, overflow: TextOverflow.ellipsis),
    onTap: () => widget.onCallContact(c),
    trailing: widget.onEditContact == null && widget.onDeleteContact == null
        ? null
        : ContactMenuButton(
            onSelected: (a) async {
              final cb = a == ContactAction.edit ? widget.onEditContact : widget.onDeleteContact;
              if (cb != null) _take(await cb(c));
            },
          ),
  );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final height = MediaQuery.sizeOf(context).height * 0.85;
    return SafeArea(
      child: SizedBox(
        height: height,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: _logMode ? _logView() : (_favMode ? _favView() : (_searchMode ? _searchView(cs) : _padView(cs))),
        ),
      ),
    );
  }

  Widget _padView(ColorScheme cs) {
    final hits = matchContacts(_contacts, digits: _number, limit: 20);
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                _number.isEmpty ? 'Nummer eingeben' : _number,
                key: const Key('dial-display'),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: _compact ? 24 : 30, color: _number.isEmpty ? cs.outline : cs.onSurface),
              ),
            ),
            if (widget.onSaveNumber != null && _number.isNotEmpty)
              IconButton(
                key: const Key('dial-save'),
                tooltip: 'Als neuen Kontakt speichern',
                icon: const Icon(Icons.person_add_alt_1),
                onPressed: () async => _take(await widget.onSaveNumber!(_number)),
              ),
            IconButton(
              tooltip: 'Letzte Stelle löschen',
              icon: const Icon(Icons.backspace_outlined),
              onPressed: _number.isEmpty ? null : _back,
            ),
          ],
        ),
        Expanded(
          // Ohne eingetippte Nummer stehen hier die Favoriten zum direkten Anrufen.
          child: _number.isEmpty
              ? (_favorites.isEmpty
                    ? const SizedBox.shrink()
                    : ListView(key: const Key('dial-fav-list'), children: [for (final c in _favorites) _contactTile(c)]))
              : ListView(
                  children: [for (final c in hits) _contactTile(c)],
                ),
        ),
        _row(const [('1', null), ('2', 'ABC'), ('3', 'DEF')]),
        _row(const [('4', 'GHI'), ('5', 'JKL'), ('6', 'MNO')]),
        _row(const [('7', 'PQRS'), ('8', 'TUV'), ('9', 'WXYZ')]),
        _row(const [('*', null), ('0', '+'), ('#', null)]),
        const SizedBox(height: 6),
        if (_sims.length >= 2) _simChips(),
        Align(
          alignment: Alignment.centerLeft,
          child: FilterChip(
            key: const Key('dial-hide-number'),
            label: const Text('Nächster Anruf ohne meine Nummer'),
            selected: Phone.hideNextNumber,
            onSelected: (v) => setState(() => Phone.hideNextNumber = v),
          ),
        ),
        Row(
          children: [
            Expanded(
              flex: 3,
              child: _smallButton(const Key('dial-favs'), Icons.star, 'Favoriten', () => setState(() => _favMode = true)),
            ),
            const SizedBox(width: 6),
            Expanded(
              flex: 3,
              child: _smallButton(const Key('dial-contacts'), Icons.contacts, 'Kontakte', () => setState(() => _searchMode = true)),
            ),
            const SizedBox(width: 6),
            Expanded(
              flex: 2,
              child: _iconButton(const Key('dial-log'), Icons.history, 'Anrufliste', _openLog),
            ),
            const SizedBox(width: 6),
            Expanded(
              flex: 2,
              child: _iconButton(const Key('dial-voicemail'), Icons.voicemail, 'Mailbox anrufen', () => Phone.voicemail(sim: _sim)),
            ),
            const SizedBox(width: 6),
            Expanded(
              flex: 4,
              child: _callButton(),
            ),
          ],
        ),
      ],
    );
  }

  /// Auswahl der SIM für Anrufe aus Feder (nur bei zwei oder mehr SIM-Karten).
  Widget _simChips() => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          const Padding(padding: EdgeInsets.only(right: 8), child: Icon(Icons.sim_card_outlined, size: 18)),
          ChoiceChip(key: const Key('dial-sim-default'), label: const Text('Standard'), selected: _sim == null, onSelected: (_) => _pickSim(null)),
          for (final s in _sims) ...[
            const SizedBox(width: 6),
            ChoiceChip(key: Key('dial-sim-${s.id}'), label: Text(s.label), selected: _sim == s.id, onSelected: (_) => _pickSim(s.id)),
          ],
        ],
      ),
    ),
  );

  /// Kleiner Knopf nur mit Symbol (Beschreibung als Tooltip).
  Widget _iconButton(Key key, IconData icon, String tooltip, VoidCallback onPressed) => Tooltip(
    message: tooltip,
    child: OutlinedButton(
      key: key,
      style: OutlinedButton.styleFrom(
        padding: EdgeInsets.zero,
        minimumSize: const Size(0, 44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      onPressed: onPressed,
      child: Icon(icon, size: 20),
    ),
  );

  /// Anrufliste: letzte Anrufe mit Rückruf per Tipp.
  Widget _logView() {
    final all = _log;
    final shown = all == null ? const <CallEntry>[] : filterCalls(all, missedOnly: _logMissedOnly);
    final now = DateTime.now();
    return Column(
      children: [
        Row(
          children: [
            IconButton(
              key: const Key('dial-log-back'),
              tooltip: 'Zurück zur Tastatur',
              icon: const Icon(Icons.dialpad),
              onPressed: () => setState(() => _logMode = false),
            ),
            const Expanded(child: Text('Anrufliste', style: TextStyle(fontSize: 20))),
            FilterChip(
              key: const Key('dial-log-missed'),
              label: const Text('Verpasst'),
              selected: _logMissedOnly,
              onSelected: (v) => setState(() => _logMissedOnly = v),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Expanded(
          child: _logDenied
              ? const Center(child: Text('Ohne die Berechtigung „Anrufliste“ kann Feder die Anrufe nicht zeigen. Erlaube sie in den App-Einstellungen von Feder.', textAlign: TextAlign.center))
              : all == null
              ? const Center(child: CircularProgressIndicator())
              : shown.isEmpty
              ? Center(child: Text(_logMissedOnly ? 'Keine verpassten Anrufe.' : 'Die Anrufliste ist leer.'))
              : ListView.builder(
                  key: const Key('dial-log-list'),
                  itemCount: shown.length,
                  itemBuilder: (context, i) {
                    final e = shown[i];
                    final cs = Theme.of(context).colorScheme;
                    final color = e.missed || e.blocked ? cs.error : cs.onSurfaceVariant;
                    final parts = [if (e.blocked) 'Blockiert', callTimeLabel(e.date, now), callDurationLabel(e.duration), if (e.sim != null) e.sim!];
                    return ListTile(
                      dense: true,
                      leading: Icon(e.blocked ? Icons.block : e.missed ? Icons.call_missed : (e.outgoing ? Icons.call_made : Icons.call_received), color: color),
                      title: Text(callEntryTitle(e, _nameIndex), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: e.missed ? cs.error : null)),
                      subtitle: Text(parts.join('  ·  '), maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: _isUnknown(e) || CallNotes.linkFor(e) != null
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (CallNotes.linkFor(e) != null)
                                  IconButton(
                                    key: Key('dial-log-note-${e.date.millisecondsSinceEpoch}'),
                                    tooltip: 'Notiz zu diesem Anruf',
                                    icon: const Icon(Icons.sticky_note_2_outlined),
                                    onPressed: () => CallNotes.open(context, e),
                                  ),
                                if (_isUnknown(e))
                                IconButton(
                                  key: const Key('dial-log-assign'),
                                  tooltip: 'Kontakt zuordnen oder anlegen',
                                  icon: const Icon(Icons.person_add_alt_1),
                                  onPressed: () => _assignNumber(e.number),
                                ),
                                const Icon(Icons.call),
                              ],
                            )
                          : const Icon(Icons.call),
                      onTap: e.number.isEmpty ? null : () => widget.onCallNumber(e.number),
                      onLongPress: () => _numberActions(e),
                    );
                  },
                ),
        ),
      ],
    );
  }

  /// Die Nummer gehört zu keinem Kontakt: Der Eintrag zeigt dann nur die Nummer.
  bool _isUnknown(CallEntry e) => e.number.isNotEmpty && callEntryTitle(e, _nameIndex) == e.number;

  /// Nummer einem vorhandenen Kontakt zufügen (der Kontakt öffnet mit der neuen Nummer zum Bestätigen)
  /// oder einen neuen Kontakt mit dieser Nummer anlegen.
  Future<void> _assignNumber(String number) async {
    final choice = await showModalBottomSheet<String>(
      useRootNavigator: false,
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: const Text('Nummer zuordnen'), subtitle: SelectableText(contextMenuBuilder: federContextMenu, number)),
            if (widget.onSaveNumber != null)
              ListTile(
                key: const Key('dial-log-new-contact'),
                leading: const Icon(Icons.person_add),
                title: const Text('Neuer Kontakt'),
                onTap: () => Navigator.of(ctx).pop('new'),
              ),
            if (widget.onEditContact != null)
              ListTile(
                key: const Key('dial-log-existing-contact'),
                leading: const Icon(Icons.person_search),
                title: const Text('Zu vorhandenem Kontakt hinzufügen'),
                onTap: () => Navigator.of(ctx).pop('existing'),
              ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'new') {
      _take(await widget.onSaveNumber!(number));
      return;
    }
    final c = await _pickContact();
    if (c == null || !mounted) return;
    final merged = c.copyWith(phones: [...c.phones, DavPhone('Mobil', number)]);
    _take(await widget.onEditContact!(merged));
  }

  Future<DavContact?> _pickContact() {
    final all = [..._contacts]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return showModalBottomSheet<DavContact>(
      useRootNavigator: false,
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        var q = '';
        return StatefulBuilder(
          builder: (ctx, setS) {
            final shown = q.isEmpty ? all : [for (final c in all) if (ContactSearch.matches(c, q)) c];
            return SafeArea(
              child: SizedBox(
                height: MediaQuery.of(ctx).size.height * 0.7,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: TextField(contextMenuBuilder: federContextMenu, 
                        key: const Key('dial-log-pick-search'),
                        autofocus: true,
                        decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'In allen Feldern suchen'),
                        onChanged: (v) => setS(() => q = v.trim().toLowerCase()),
                      ),
                    ),
                    Expanded(
                      child: shown.isEmpty
                          ? const Center(child: Text('Kein Kontakt gefunden.'))
                          : ListView.builder(
                              itemCount: shown.length,
                              itemBuilder: (_, i) => ListTile(
                                dense: true,
                                title: Text(shown[i].name, maxLines: 1, overflow: TextOverflow.ellipsis),
                                onTap: () => Navigator.of(ctx).pop(shown[i]),
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _note(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<bool> _confirm(String title, String text, String yes) async =>
      await showDialog<bool>(
        useRootNavigator: false,
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Abbrechen')),
            FilledButton(key: const Key('dial-log-confirm'), onPressed: () => Navigator.of(ctx).pop(true), child: Text(yes)),
          ],
        ),
      ) ??
      false;

  Future<void> _block(CallEntry e) async {
    if (!await _confirm('Nummer sperren?', '${e.number} erreicht dich dann nicht mehr. Aufheben kannst du das in den Einstellungen unter „Gesperrte und unbekannte Anrufer“.', 'Sperren')) return;
    final ok = await _phone.blockNumber(e.number);
    _note(ok ? 'Nummer gesperrt.' : 'Sperren geht nur, wenn Feder die Telefon-App ist.');
  }

  Future<void> _deleteEntries(CallEntry e, {required bool all}) async {
    final ok = await _confirm(
      all ? 'Alle Einträge dieser Nummer löschen?' : 'Diesen Eintrag löschen?',
      'Gelöscht wird in der Anrufliste von Android, also auch für andere Apps. Feders Anrufjournal und Notizen bleiben.',
      'Löschen',
    );
    if (!ok) return;
    final n = await CallLogReader.delete(e.number, only: all ? null : e);
    if (n <= 0) {
      _note('Nichts gelöscht. Feder braucht dafür die Berechtigung „Anrufliste“.');
      return;
    }
    if (!mounted) return;
    setState(() {
      _log = [
        for (final x in _log ?? const <CallEntry>[])
          if (all ? x.number != e.number : !(x.number == e.number && x.date == e.date)) x,
      ];
    });
  }

  /// Lange drücken auf einen Eintrag der Anrufliste: Nummer sehen, kopieren, teilen, sperren, löschen.
  Future<void> _numberActions(CallEntry e) async {
    await showModalBottomSheet<void>(
      useRootNavigator: false,
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(callEntryTitle(e, _nameIndex)),
              subtitle: SelectableText(contextMenuBuilder: federContextMenu, e.number, key: const Key('dial-log-number')),
            ),
            if (_isUnknown(e))
              ListTile(
                key: const Key('dial-log-assign-sheet'),
                leading: const Icon(Icons.person_add_alt_1),
                title: const Text('Kontakt zuordnen oder anlegen'),
                subtitle: const Text('Die Nummer gehört noch zu keinem Kontakt.'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  unawaited(_assignNumber(e.number));
                },
              ),
            if (e.number.isNotEmpty)
            ListTile(
              key: const Key('dial-log-copy'),
              leading: const Icon(Icons.copy),
              title: const Text('Nummer kopieren'),
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: e.number));
                if (ctx.mounted) Navigator.of(ctx).pop();
                if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Nummer kopiert.')));
              },
            ),
            if (e.number.isNotEmpty)
            ListTile(
              key: const Key('dial-log-share'),
              leading: const Icon(Icons.share),
              title: const Text('Nummer teilen'),
              onTap: () async {
                Navigator.of(ctx).pop();
                await shareOrMail(context, ShareParams(text: e.number));
              },
            ),
            if (e.number.isNotEmpty)
              ListTile(
                key: const Key('dial-log-block'),
                leading: const Icon(Icons.block),
                title: const Text('Nummer sperren'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  unawaited(_block(e));
                },
              ),
            ListTile(
              key: const Key('dial-log-delete'),
              leading: const Icon(Icons.delete_outline),
              title: const Text('Diesen Eintrag löschen'),
              onTap: () {
                Navigator.of(ctx).pop();
                unawaited(_deleteEntries(e, all: false));
              },
            ),
            if (e.number.isNotEmpty)
              ListTile(
                key: const Key('dial-log-delete-all'),
                leading: const Icon(Icons.delete_sweep_outlined),
                title: const Text('Alle Einträge dieser Nummer löschen'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  unawaited(_deleteEntries(e, all: true));
                },
              ),
          ],
        ),
        ),
      ),
    );
  }

  /// Kleiner Knopf mit Symbol und einzeiligem Text, der bei Platzmangel schrumpft statt umzubrechen.
  Widget _smallButton(Key key, IconData icon, String label, VoidCallback onPressed) => OutlinedButton(
    key: key,
    style: OutlinedButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
      minimumSize: const Size(0, 44),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    onPressed: onPressed,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 16), const SizedBox(width: 4), Text(label, maxLines: 1, softWrap: false, style: const TextStyle(fontSize: 13))]),
    ),
  );

  /// Grün „Anrufen“, bei klingelndem Anruf zusätzlich „Annehmen“, bei laufendem Anruf rot „Auflegen“.
  Widget _callButton() {
    ButtonStyle st(Color c) => FilledButton.styleFrom(backgroundColor: c, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12), minimumSize: const Size(0, 44), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)));
    if (_phone.state == CallState.idle) {
      return FilledButton.icon(
        key: const Key('dial-call'),
        style: st(const Color(0xFF2E7D32)),
        onPressed: _number.isEmpty ? null : () => widget.onCallNumber(_number),
        icon: const Icon(Icons.call, size: 18),
        label: const FittedBox(fit: BoxFit.scaleDown, child: Text('Anrufen', maxLines: 1, softWrap: false)),
      );
    }
    final ringing = _phone.state == CallState.ringing;
    return Row(
      children: [
        if (ringing)
          Expanded(
            child: FilledButton.icon(
              key: const Key('dial-answer'),
              style: st(const Color(0xFF2E7D32)),
              onPressed: _phone.answer,
              icon: const Icon(Icons.call),
              label: const Text('Annehmen'),
            ),
          ),
        if (ringing) const SizedBox(width: 6),
        Expanded(
          child: FilledButton.icon(
            key: const Key('dial-hangup'),
            style: st(const Color(0xFFC62828)),
            onPressed: _phone.hangup,
            icon: const Icon(Icons.call_end),
            label: Text(ringing ? 'Ablehnen' : 'Auflegen'),
          ),
        ),
      ],
    );
  }

  /// Kontakt-Favoriten (in Nextcloud als Favorit markiert oder auf der Startseite gewählt).
  Widget _favView() {
    return Column(
      children: [
        Row(
          children: [
            IconButton(
              key: const Key('dial-favs-back'),
              tooltip: 'Zurück zur Tastatur',
              icon: const Icon(Icons.dialpad),
              onPressed: () => setState(() => _favMode = false),
            ),
            const Expanded(child: Text('Favoriten', style: TextStyle(fontSize: 20))),
          ],
        ),
        const SizedBox(height: 4),
        Expanded(
          child: _favorites.isEmpty
              ? const Center(child: Text('Noch keine Favoriten. Auf der Startseite im Bereich „Kontakte“ auf + tippen oder in Nextcloud einen Kontakt als Favorit markieren.', textAlign: TextAlign.center))
              : ListView(children: [for (final c in _favorites) _contactTile(c)]),
        ),
      ],
    );
  }

  Widget _searchView(ColorScheme cs) {
    final hits = matchContacts(_contacts, name: _search.text, digits: _search.text, limit: 200);
    return Column(
      children: [
        Row(
          children: [
            IconButton(tooltip: 'Zurück zur Tastatur', icon: const Icon(Icons.dialpad), onPressed: () => setState(() => _searchMode = false)),
            if (widget.onNewContact != null) IconButton(key: const Key('dial-new-contact'), tooltip: 'Neuer Kontakt', icon: const Icon(Icons.person_add_alt_1), onPressed: () async => _take(await widget.onNewContact!())),
            Expanded(
              child: TextField(contextMenuBuilder: federContextMenu, 
                key: const Key('dial-search'),
                controller: _search,
                autofocus: true,
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'In allen Feldern suchen', isDense: true),
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Expanded(
          child: _contacts.isEmpty
              ? const Center(child: Text('Keine Kontakte geladen. Sie werden gerade geholt oder die Nextcloud-Anmeldung und das Netz fehlen.'))
              : ListView.builder(
                  itemCount: hits.length,
                  itemBuilder: (context, i) => _contactTile(hits[i]),
                ),
        ),
      ],
    );
  }
}
