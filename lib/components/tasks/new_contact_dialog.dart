import 'package:saber/components/theming/feder_context_menu.dart';
import 'dart:typed_data';

import 'package:saber/components/phone_call_button.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/tasks/contact_calls_section.dart';
import 'package:saber/components/tasks/contact_photo.dart';
import 'package:saber/components/tasks/contact_photo_crop.dart';
import 'package:saber/components/wheel_picker.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

/// Ergebnis von [showNewContactDialog]: der angelegte Kontakt und ob er als Favorit
/// auf der Startseite erscheinen soll.
class NewContactResult {
  const NewContactResult(this.contact, {required this.favorite});
  final DavContact contact;
  final bool favorite;
}

/// Kontakt erfassen: wird als vCard im gewählten Nextcloud-Adressbuch gespeichert
/// (nichts liegt nur auf dem Gerät). [phone] belegt die Mobilnummer vor.
Future<NewContactResult?> showNewContactDialog(BuildContext context, {String phone = ''}) {
  return showDialog<NewContactResult>(useRootNavigator: false, 
    context: context,
    builder: (_) => NewContactDialog(phone: phone),
  );
}

/// Bestehenden Kontakt ändern: lädt die vCard, ändert nur die hier gezeigten Felder
/// (Foto, Adresse und weitere Felder bleiben erhalten).
Future<NewContactResult?> showEditContactDialog(BuildContext context, DavContact contact) {
  return showDialog<NewContactResult>(useRootNavigator: false, 
    context: context,
    builder: (_) => NewContactDialog(edit: contact),
  );
}

/// Ein Zusatzfeld im Dialog: Bezeichnung und Wert, als Text oder als Datum.
class _FieldRow {
  _FieldRow({String label = '', String value = '', this.date = false, this.when, this.noYear = false})
      : label = TextEditingController(text: label),
        value = TextEditingController(text: value);
  final TextEditingController label, value;
  bool date;
  DateTime? when;
  bool noYear;

  void dispose() {
    label.dispose();
    value.dispose();
  }
}

/// `JJJJ-MM-TT` oder `--MM-TT` als Datum (ohne Jahr: 2000 als Platzhalter) und ob das Jahr fehlt.
(DateTime?, bool) parseContactDate(String b) {
  final full = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(b);
  if (full != null) return (DateTime(int.parse(full.group(1)!), int.parse(full.group(2)!), int.parse(full.group(3)!)), false);
  final md = RegExp(r'^--(\d{2})-(\d{2})$').firstMatch(b);
  if (md != null) return (DateTime(2000, int.parse(md.group(1)!), int.parse(md.group(2)!)), true);
  return (null, false);
}

/// Datum für die vCard: `JJJJ-MM-TT` oder ohne Jahr `--MM-TT`; leer ohne Datum.
String contactDateString(DateTime? d, {required bool noYear}) {
  if (d == null) return '';
  String two(int n) => n.toString().padLeft(2, '0');
  return noYear ? '--${two(d.month)}-${two(d.day)}' : '${d.year.toString().padLeft(4, '0')}-${two(d.month)}-${two(d.day)}';
}

String _showDate(DateTime d, bool noYear) => '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${noYear ? '' : d.year}';

class NewContactDialog extends StatefulWidget {
  const NewContactDialog({super.key, this.phone = '', this.edit});

  final String phone;

  /// Gesetzt: vorhandenen Kontakt ändern statt neu anlegen.
  final DavContact? edit;

  @override
  State<NewContactDialog> createState() => _NewContactDialogState();
}

class _NewContactDialogState extends State<NewContactDialog> {
  late final _first = TextEditingController();
  late final _last = TextEditingController();
  late final _org = TextEditingController();
  late final _mobile = TextEditingController(text: widget.phone);
  late final _work = TextEditingController();
  late final _home = TextEditingController();
  final _other = TextEditingController();
  late final _mail = TextEditingController();
  final _note = TextEditingController();
  List<DavCollection>? _books;
  DavCollection? _book;
  String? _loadError;
  String? _error;
  var _favorite = false;
  var _saving = false;
  var _loadingCard = false;
  Uint8List? _photo;
  var _photoChanged = false;
  var _photoRemoved = false;
  DateTime? _bday;
  var _bdayNoYear = false;

  /// Privat- und Arbeitsadresse: Straße, PLZ, Ort, Land. Die Region bleibt unverändert erhalten.
  final _adrHome = List.generate(4, (_) => TextEditingController());
  final _adrWork = List.generate(4, (_) => TextEditingController());
  var _homeRegion = '', _workRegion = '';
  final _url = TextEditingController();
  final _rows = <_FieldRow>[];

  /// Das zuletzt gewählte Originalbild (zum erneuten Einpassen ohne Qualitätsverlust).
  Uint8List? _photoOriginal;

  @override
  void initState() {
    super.initState();
    final e = widget.edit;
    if (e == null) {
      _load();
    } else {
      _favorite = stows.dashFavContacts.value.contains(e.uid);
      _photo = e.photo;
      _loadCard(e);
    }
  }

  Future<void> _loadCard(DavContact e) async {
    setState(() => _loadingCard = true);
    try {
      final text = await NextcloudDav.fetchContactCard(e);
      final d = DavContacts.detail(text);
      if (!mounted) return;
      final other = <String>[];
      var m = false, w = false, h = false;
      for (final p in d.phones) {
        if (p.label == 'Mobil' && !m) {
          _mobile.text = p.number;
          m = true;
        } else if (p.label == 'Arbeit' && !w) {
          _work.text = p.number;
          w = true;
        } else if (p.label == 'Privat' && !h) {
          _home.text = p.number;
          h = true;
        } else {
          other.add(p.number);
        }
      }
      setState(() {
        _first.text = d.first;
        _last.text = d.last;
        _org.text = d.org;
        _mail.text = d.email;
        _note.text = d.note;
        _other.text = other.join('\n');
        final (bd, ny) = parseContactDate(d.birthday);
        _bday = bd;
        _bdayNoYear = ny;
        void adr(List<TextEditingController> c, List<String> a, void Function(String) region) {
          if (a.length < 5) return;
          c[0].text = a[0];
          c[1].text = a[3];
          c[2].text = a[1];
          c[3].text = a[4];
          region(a[2]);
        }
        adr(_adrHome, d.home, (r) => _homeRegion = r);
        adr(_adrWork, d.work, (r) => _workRegion = r);
        _url.text = d.url;
        for (final f in d.fields) {
          final (day, noYear) = f.date ? parseContactDate(f.value) : (null, false);
          _rows.add(_FieldRow(label: f.label, value: f.date ? '' : f.value, date: f.date, when: day, noYear: noYear));
        }
        if (!_photoChanged && !_photoRemoved) _photo ??= DavContacts.parse(text).firstOrNull?.photo;
        _loadingCard = false;
      });
    } on Object catch (err) {
      if (mounted) {
        setState(() {
          _loadingCard = false;
          _loadError = 'Kontakt nicht ladbar: $err';
        });
      }
    }
  }

  @override
  void dispose() {
    for (final c in [_first, _last, _org, _mobile, _work, _home, _other, _mail, _note, _url, ..._adrHome, ..._adrWork]) {
      c.dispose();
    }
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final reason = NextcloudDav.notReadyReason();
    if (reason != null) {
      setState(() => _loadError = reason);
      return;
    }
    try {
      final all = await NextcloudDav.fetchCollections(NcKind.contact);
      if (!mounted) return;
      final last = stows.contactLastBook.value;
      setState(() {
        _books = all;
        _book = all.cast<DavCollection?>().firstWhere((c) => c!.url.toString() == last, orElse: () => all.length == 1 ? all.first : null);
        if (all.isEmpty) _loadError = 'Kein Adressbuch gefunden. Lege in Nextcloud zuerst eines an.';
      });
    } on Object catch (e) {
      if (mounted) setState(() => _loadError = 'Adressbücher nicht ladbar: $e');
    }
  }

  String get _birthdayText => contactDateString(_bday, noYear: _bdayNoYear);

  List<List<String>> get _addressRows => [
    if (_adrHome.any((c) => c.text.trim().isNotEmpty)) ['1', _adrHome[0].text.trim(), _adrHome[2].text.trim(), _homeRegion, _adrHome[1].text.trim(), _adrHome[3].text.trim()],
    if (_adrWork.any((c) => c.text.trim().isNotEmpty)) ['2', _adrWork[0].text.trim(), _adrWork[2].text.trim(), _workRegion, _adrWork[1].text.trim(), _adrWork[3].text.trim()],
  ];

  List<DavField> get _fieldList => [
    for (final r in _rows)
      if (r.label.text.trim().isNotEmpty)
        if (r.date ? r.when != null : r.value.text.trim().isNotEmpty)
          DavField(r.label.text.trim(), r.date ? contactDateString(r.when, noYear: r.noYear) : r.value.text.trim(), date: r.date),
  ];

  Future<void> _save() async {
    final first = _first.text.trim(), last = _last.text.trim(), org = _org.text.trim();
    final phones = [
      if (_mobile.text.trim().isNotEmpty) DavPhone('Mobil', _mobile.text.trim()),
      if (_work.text.trim().isNotEmpty) DavPhone('Arbeit', _work.text.trim()),
      if (_home.text.trim().isNotEmpty) DavPhone('Privat', _home.text.trim()),
      for (final l in _other.text.split('\n')) if (l.trim().isNotEmpty) DavPhone('Telefon', l.trim()),
    ];
    if (first.isEmpty && last.isEmpty && org.isEmpty && phones.isEmpty) {
      setState(() => _error = 'Mindestens Name, Firma oder eine Nummer eintragen.');
      return;
    }
    final edit = widget.edit;
    if (edit != null) {
      setState(() {
        _saving = true;
        _error = null;
      });
      try {
        await NextcloudDav.updateContact(edit, firstName: first, lastName: last, organization: org, phones: phones, email: _mail.text, note: _note.text, photo: _photoChanged ? _photo : null, removePhoto: _photoRemoved, birthday: _birthdayText, addresses: _addressRows, webUrl: _url.text, fields: _fieldList);
        final name = [first, last].where((s) => s.isNotEmpty).join(' ');
        final c = edit.copyWith(name: name.isNotEmpty ? name : (org.isNotEmpty ? org : (phones.isNotEmpty ? phones.first.number : edit.name)), phones: phones, photo: _photoChanged ? _photo : null, clearPhoto: _photoRemoved);
        if (mounted) Navigator.of(context).pop(NewContactResult(c, favorite: _favorite));
      } on Object catch (e) {
        if (mounted) {
          setState(() {
            _saving = false;
            _error = 'Speichern fehlgeschlagen: $e';
          });
        }
      }
      return;
    }
    final book = _book;
    if (book == null) {
      setState(() => _error = 'Adressbuch wählen.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final uid = await NextcloudDav.createContact(
        book: book,
        firstName: first,
        lastName: last,
        phones: phones,
        email: _mail.text,
        organization: org,
        note: _note.text,
        photo: _photo,
        birthday: _birthdayText,
        addresses: _addressRows,
        webUrl: _url.text,
        fields: _fieldList,
      );
      stows.contactLastBook.value = book.url.toString();
      final name = [first, last].where((s) => s.isNotEmpty).join(' ');
      final contact = DavContact(uid: uid, name: name.isNotEmpty ? name : (org.isNotEmpty ? org : phones.first.number), phones: phones, photo: _photo, href: book.url.resolve('$uid.vcf').path);
      if (mounted) Navigator.of(context).pop(NewContactResult(contact, favorite: _favorite));
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Speichern fehlgeschlagen: $e';
        });
      }
    }
  }

  Future<void> _pickPhoto() async {
    final p = await pickContactPhotoWithSource(context);
    if (p == null || !mounted) return;
    setState(() {
      _photo = p.photo;
      _photoOriginal = p.original;
      _photoChanged = true;
      _photoRemoved = false;
    });
  }

  /// Vorhandenes Foto neu einpassen (größer, kleiner, verschieben).
  Future<void> _fitPhoto() async {
    final src = _photoOriginal ?? _photo;
    if (src == null) return;
    final out = await showContactPhotoCrop(context, src);
    if (out == null || !mounted) return;
    setState(() {
      _photo = out;
      _photoChanged = true;
      _photoRemoved = false;
    });
  }

  Future<void> _pickBirthday() async {
    final d = await wheelDate(context: context, initialDate: _bday ?? DateTime(1980, 1, 1), firstDate: DateTime(1900), lastDate: DateTime.now());
    if (d != null && mounted) setState(() => _bday = d);
  }

  Future<void> _pickRowDate(_FieldRow r) async {
    final d = await wheelDate(context: context, initialDate: r.when ?? DateTime.now(), firstDate: DateTime(1900), lastDate: DateTime(2100));
    if (d != null && mounted) setState(() => r.when = d);
  }

  Widget _adrBlock(String key, String title, List<TextEditingController> c) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(padding: const EdgeInsets.only(top: 12), child: Text(title, style: Theme.of(context).textTheme.labelLarge)),
      _field('$key-street', c[0], 'Straße und Nr.', cap: TextCapitalization.words),
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(
          children: [
            SizedBox(width: 100, child: TextField(contextMenuBuilder: federContextMenu, key: Key('$key-zip'), controller: c[1], keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'PLZ', isDense: true, border: OutlineInputBorder()))),
            const SizedBox(width: 8),
            Expanded(child: TextField(contextMenuBuilder: federContextMenu, key: Key('$key-city'), controller: c[2], textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Ort', isDense: true, border: OutlineInputBorder()))),
          ],
        ),
      ),
      _field('$key-country', c[3], 'Land', cap: TextCapitalization.words),
    ],
  );

  Widget _birthdayRow() => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            key: const Key('new-contact-birthday'),
            icon: const Icon(Icons.cake_outlined, size: 18),
            label: Text(_bday == null ? 'Geburtstag' : 'Geburtstag: ${_showDate(_bday!, _bdayNoYear)}'),
            onPressed: _saving ? null : _pickBirthday,
          ),
        ),
        if (_bday != null) ...[
          Tooltip(
            message: 'Jahr unbekannt',
            child: Checkbox(key: const Key('new-contact-birthday-noyear'), value: _bdayNoYear, onChanged: (v) => setState(() => _bdayNoYear = v ?? false)),
          ),
          const Text('ohne Jahr'),
          IconButton(key: const Key('new-contact-birthday-clear'), tooltip: 'Geburtstag entfernen', icon: const Icon(Icons.close), onPressed: () => setState(() {
            _bday = null;
            _bdayNoYear = false;
          })),
        ],
      ],
    ),
  );

  Widget _fieldRows() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(padding: const EdgeInsets.only(top: 12), child: Text('Weitere Felder (z. B. Hochzeitstag, Kundennummer)', style: Theme.of(context).textTheme.labelLarge)),
      for (var i = 0; i < _rows.length; i++)
        Padding(
          key: ObjectKey(_rows[i]),
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 110, child: TextField(contextMenuBuilder: federContextMenu, key: Key('new-contact-extra-label-$i'), controller: _rows[i].label, decoration: const InputDecoration(labelText: 'Bezeichnung', isDense: true, border: OutlineInputBorder()))),
              const SizedBox(width: 6),
              Expanded(
                child: _rows[i].date
                    ? OutlinedButton(key: Key('new-contact-extra-date-$i'), onPressed: () => _pickRowDate(_rows[i]), child: Text(_rows[i].when == null ? 'Datum wählen' : _showDate(_rows[i].when!, _rows[i].noYear)))
                    : TextField(contextMenuBuilder: federContextMenu, key: Key('new-contact-extra-value-$i'), controller: _rows[i].value, decoration: const InputDecoration(labelText: 'Wert', isDense: true, border: OutlineInputBorder())),
              ),
              PopupMenuButton<String>(
                key: Key('new-contact-extra-menu-$i'),
                onSelected: (v) => setState(() {
                  final r = _rows[i];
                  switch (v) {
                    case 'date':
                      r.date = !r.date;
                    case 'noyear':
                      r.noYear = !r.noYear;
                    case 'del':
                      _rows.removeAt(i).dispose();
                  }
                }),
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'date', child: Text(_rows[i].date ? 'Als Text' : 'Als Datum')),
                  if (_rows[i].date) PopupMenuItem(value: 'noyear', child: Text(_rows[i].noYear ? 'Mit Jahr' : 'Ohne Jahr')),
                  const PopupMenuItem(value: 'del', child: Text('Feld entfernen')),
                ],
              ),
            ],
          ),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(key: const Key('new-contact-extra-add'), icon: const Icon(Icons.add), label: const Text('Feld hinzufügen'), onPressed: () => setState(() => _rows.add(_FieldRow()))),
      ),
    ],
  );

  Widget _field(String key, TextEditingController c, String label, {TextInputType? type, TextCapitalization cap = TextCapitalization.none, int lines = 1}) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: TextField(contextMenuBuilder: federContextMenu, 
      key: Key(key),
      controller: c,
      keyboardType: type,
      textCapitalization: cap,
      minLines: lines,
      maxLines: lines,
      decoration: type == TextInputType.phone || key == 'new-contact-other' ? withPhoneCall(InputDecoration(labelText: label, isDense: true, border: const OutlineInputBorder()), c) : InputDecoration(labelText: label, isDense: true, border: const OutlineInputBorder()),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(widget.edit == null ? 'Neuer Kontakt' : 'Kontakt bearbeiten'),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    key: const Key('new-contact-avatar'),
                    radius: 36,
                    backgroundColor: cs.primaryContainer,
                    foregroundColor: cs.onPrimaryContainer,
                    backgroundImage: _photo == null ? null : MemoryImage(_photo!),
                    child: _photo == null ? const Icon(Icons.person, size: 36) : null,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton.icon(
                          key: const Key('new-contact-photo'),
                          icon: const Icon(Icons.add_a_photo, size: 18),
                          label: Text(_photo == null ? 'Foto' : 'Foto ändern'),
                          onPressed: _saving ? null : _pickPhoto,
                        ),
                        if (_photo != null)
                          TextButton(key: const Key('new-contact-photo-fit'), onPressed: _saving ? null : _fitPhoto, child: const Text('Einpassen')),
                        if (_photo != null)
                          TextButton(
                            key: const Key('new-contact-photo-remove'),
                            onPressed: _saving ? null : () => setState(() {
                              _photo = null;
                              _photoOriginal = null;
                              _photoChanged = false;
                              _photoRemoved = true;
                            }),
                            child: const Text('Entfernen'),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              if (widget.edit case final c?) ContactCallsSection(name: c.name, numbers: [for (final p in c.phones) p.number]),
              _field('new-contact-first', _first, 'Vorname', cap: TextCapitalization.words),
              _field('new-contact-last', _last, 'Nachname', cap: TextCapitalization.words),
              _field('new-contact-org', _org, 'Firma', cap: TextCapitalization.words),
              _field('new-contact-mobile', _mobile, 'Mobil', type: TextInputType.phone),
              _field('new-contact-work', _work, 'Arbeit', type: TextInputType.phone),
              _field('new-contact-home', _home, 'Privat', type: TextInputType.phone),
              if (widget.edit != null) _field('new-contact-other', _other, 'Weitere Nummern (je Zeile eine)', type: TextInputType.multiline, lines: 2),
              _field('new-contact-mail', _mail, 'E-Mail', type: TextInputType.emailAddress),
              _birthdayRow(),
              _adrBlock('new-contact-adr-home', 'Adresse privat', _adrHome),
              _adrBlock('new-contact-adr-work', 'Adresse Arbeit', _adrWork),
              _field('new-contact-url', _url, 'Webseite', type: TextInputType.url),
              _fieldRows(),
              _field('new-contact-note', _note, 'Notiz', lines: 2),
              const SizedBox(height: 8),
              if (widget.edit != null)
                (_loadingCard ? const LinearProgressIndicator() : (_loadError != null ? Text(_loadError!, style: TextStyle(color: cs.error)) : const SizedBox.shrink()))
              else if (_books == null && _loadError == null)
                const LinearProgressIndicator()
              else if (_loadError != null)
                Text(_loadError!, style: TextStyle(color: cs.error))
              else
                DropdownButtonFormField<DavCollection>(
                  key: const Key('new-contact-book'),
                  initialValue: _book,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Adressbuch', isDense: true, border: OutlineInputBorder()),
                  items: [for (final b in _books!) DropdownMenuItem(value: b, child: Text(b.name))],
                  onChanged: (b) => setState(() => _book = b),
                ),
              SwitchListTile(
                key: const Key('new-contact-fav'),
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Auf der Startseite als Favorit'),
                value: _favorite,
                onChanged: (v) => setState(() => _favorite = v),
              ),
              if (_error != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(_error!, style: TextStyle(color: cs.error))),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Abbrechen')),
        FilledButton(key: const Key('new-contact-save'), onPressed: _saving || _loadingCard || _loadError != null ? null : _save, child: Text(_saving ? 'Speichere …' : 'Speichern')),
      ],
    );
  }
}
