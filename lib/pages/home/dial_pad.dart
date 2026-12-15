import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/tasks/contact_avatar.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/components/tasks/contact_actions.dart';
import 'package:saber/data/phone_state.dart';

/// Nur Ziffern und Wählzeichen einer Nummer (für den Vergleich).
String dialDigits(String s) => s.replaceAll(RegExp(r'[^0-9*#+]'), '');

/// Kontakte, deren Nummer die eingetippten Ziffern enthält (ohne Leerzeichen und Striche).
/// Mit [name] zusätzlich Treffer im Namen. Höchstens [limit] Treffer.
List<DavContact> matchContacts(List<DavContact> all, {String digits = '', String name = '', int limit = 50}) {
  final d = dialDigits(digits);
  final q = name.trim().toLowerCase();
  final out = <DavContact>[];
  for (final c in all) {
    final byName = q.isNotEmpty && c.name.toLowerCase().contains(q);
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
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _DialPad(contacts: contacts, favorites: favorites, onCallNumber: onCallNumber, onCallContact: onCallContact, onSaveNumber: onSaveNumber, onNewContact: onNewContact, onEditContact: onEditContact, onDeleteContact: onDeleteContact, liveContacts: liveContacts),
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
    _liveChanged();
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
          child: _favMode ? _favView() : (_searchMode ? _searchView(cs) : _padView(cs)),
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
              flex: 4,
              child: _callButton(),
            ),
          ],
        ),
      ],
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
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Name oder Nummer suchen', isDense: true),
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
