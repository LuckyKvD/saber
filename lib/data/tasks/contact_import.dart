import 'dart:typed_data';

import 'package:saber/data/android_contacts.dart';
import 'package:saber/data/tasks/contact_duplicates.dart';
import 'package:saber/data/tasks/contact_groups.dart';
import 'package:saber/data/tasks/contact_sync_diff.dart';
import 'package:saber/data/tasks/dav_contacts.dart';

enum ImportKind { create, enrich }

/// Ein Vorschlag: eine Person aus dem Telefonbuch, die in Nextcloud ganz fehlt (anlegen)
/// oder dort unvollständig ist (ergänzen).
class ImportItem {
  const ImportItem({
    required this.kind,
    required this.name,
    required this.from,
    required this.phones,
    required this.emails,
    required this.groups,
    required this.hasPhoto,
    this.existing,
    this.first = '',
    this.last = '',
    this.org = '',
    this.note = '',
    this.birthday = '',
    this.addresses = const [],
    this.urls = const [],
  });

  final ImportKind kind;
  final String name;

  /// Die Telefonbuch-Einträge dieser Person (aus allen gewählten Konten).
  final List<AndroidContact> from;

  /// Anlegen: alle Nummern. Ergänzen: nur die, die Nextcloud fehlen.
  final List<DavPhone> phones;
  final List<String> emails;
  final List<String> groups;
  final bool hasPhoto;
  final DavContact? existing;
  final String first, last, org, note, birthday;
  final List<List<String>> addresses;
  final List<String> urls;

  /// Kurzbeschreibung für die Liste.
  String get summary {
    if (kind == ImportKind.create) {
      return 'neu${phones.isEmpty ? '' : ' · ${phones.length} Nr.'}${emails.isEmpty ? '' : ' · ${emails.length} E-Mail'}${hasPhoto ? ' · Foto' : ''}${groups.isEmpty ? '' : ' · Gruppen: ${groups.join(', ')}'}';
    }
    final parts = [
      if (phones.isNotEmpty) '+${phones.length} Nr.',
      if (emails.isNotEmpty) '+${emails.length} E-Mail',
      if (hasPhoto) '+Foto',
      if (groups.isNotEmpty) '+Gruppen: ${groups.join(', ')}',
      if (birthday.isNotEmpty) '+Geburtstag',
      if (addresses.isNotEmpty) '+Adresse',
      if (urls.isNotEmpty) '+Webseite',
    ];
    return 'ergänzen: ${parts.join(' · ')}';
  }
}

/// Plant die Übertragung der Telefonbuch-Kontakte nach Nextcloud. Ändert nichts, bis [run] aufgerufen wird.
abstract class ContactImport {
  static String? _key(String name, Iterable<String> phones) {
    final n = ContactDuplicates.nameKey(name);
    if (n != null) return 'n:$n';
    for (final p in phones) {
      final k = ContactDuplicates.phoneKey(p);
      if (k != null) return 't:$k';
    }
    return null;
  }

  static String _pk(String number) => ContactDuplicates.phoneKey(number) ?? number.replaceAll(RegExp(r'\s'), '');

  static String _firstNonEmpty(Iterable<String> l) => l.firstWhere((s) => s.trim().isNotEmpty, orElse: () => '').trim();

  /// [sources]: Schlüssel der Telefonbuch-Konten, die übertragen werden sollen.
  /// [skipped] zählt Kontakte ohne verwertbaren Namen und ohne Nummer.
  static ({List<ImportItem> items, int skipped}) plan(List<DavContact> nextcloud, List<AndroidContact> android, {required Set<String> sources}) {
    final byKey = <String, List<AndroidContact>>{};
    var skipped = 0;
    for (final a in android) {
      if (!sources.contains(a.sourceKey)) continue;
      final k = _key(a.shownName, a.phones.map((p) => p.number));
      if (k == null) {
        skipped++;
        continue;
      }
      byKey.putIfAbsent(k, () => []).add(a);
    }
    final ncByKey = <String, DavContact>{};
    for (final c in nextcloud) {
      final k = _key(c.name, c.phones.map((p) => p.number));
      if (k != null) ncByKey.putIfAbsent(k, () => c);
    }
    final out = <ImportItem>[];
    for (final e in byKey.entries) {
      final list = e.value;
      final phones = <String, DavPhone>{};
      for (final a in list) {
        for (final p in a.phones) {
          phones.putIfAbsent(_pk(p.number), () => p);
        }
      }
      final mails = <String, String>{};
      for (final a in list) {
        for (final m in a.emails) {
          mails.putIfAbsent(ContactDuplicates.emailKey(m) ?? m.trim().toLowerCase(), () => m.trim());
        }
      }
      final groups = <String, String>{};
      for (final a in list) {
        for (final g in ContactSyncDiff.userGroups(a.groups)) {
          groups.putIfAbsent(g.toLowerCase(), () => g);
        }
      }
      final adr = <String, List<String>>{};
      for (final a in list) {
        for (final x in a.addresses) {
          final row = ['${x.type}', x.street, x.city, x.region, x.zip, x.country];
          adr.putIfAbsent(row.skip(1).join('|').toLowerCase(), () => row);
        }
      }
      final urls = {for (final a in list) for (final u in a.urls) u.trim()}..remove('');
      final hasPhoto = list.any((a) => a.hasPhoto);
      final named = list.firstWhere((a) => a.first.trim().isNotEmpty || a.last.trim().isNotEmpty, orElse: () => list.first);
      final display = _firstNonEmpty(list.map((a) => a.shownName));
      final existing = ncByKey[e.key];
      if (existing == null) {
        out.add(ImportItem(
          kind: ImportKind.create,
          name: display,
          from: list,
          phones: phones.values.toList(),
          emails: mails.values.toList(),
          groups: groups.values.toList(),
          hasPhoto: hasPhoto,
          first: named.first.trim(),
          last: named.last.trim(),
          org: _firstNonEmpty(list.map((a) => a.org)),
          note: _firstNonEmpty(list.map((a) => a.note)),
          birthday: _firstNonEmpty(list.map((a) => a.birthday)),
          addresses: adr.values.toList(),
          urls: urls.toList(),
        ));
      } else {
        final havePhones = {for (final p in existing.phones) _pk(p.number)};
        final haveMails = {for (final m in existing.emails) ContactDuplicates.emailKey(m) ?? m.trim().toLowerCase()};
        final haveGroups = {for (final g in ContactGroups.of(existing)) g.toLowerCase()};
        final addPhones = [for (final en in phones.entries) if (!havePhones.contains(en.key)) en.value];
        final addMails = [for (final en in mails.entries) if (!haveMails.contains(en.key)) en.value];
        final addGroups = [for (final en in groups.entries) if (!haveGroups.contains(en.key)) en.value];
        final addPhoto = existing.photo == null && hasPhoto;
        // Geburtstag, Adresse und Webseite werden nur ergänzt, wenn sie in Nextcloud ganz fehlen.
        final bday = _firstNonEmpty(list.map((a) => a.birthday));
        final addBday = existing.birthday.isEmpty && bday.isNotEmpty;
        final addAdr = existing.addresses.isEmpty && adr.isNotEmpty;
        final addUrl = existing.urls.isEmpty && urls.isNotEmpty;
        if (addPhones.isEmpty && addMails.isEmpty && addGroups.isEmpty && !addPhoto && !addBday && !addAdr && !addUrl) continue;
        out.add(ImportItem(
          kind: ImportKind.enrich,
          name: existing.name,
          from: list,
          existing: existing,
          phones: addPhones,
          emails: addMails,
          groups: addGroups,
          hasPhoto: addPhoto,
          note: _firstNonEmpty(list.map((a) => a.note)),
          birthday: addBday ? bday : '',
          addresses: addAdr ? adr.values.toList() : const [],
          urls: addUrl ? urls.toList() : const [],
        ));
      }
    }
    out.sort((a, b) {
      final c = a.kind.index.compareTo(b.kind.index);
      return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return (items: out, skipped: skipped);
  }

  /// Teilt einen Anzeigenamen in Vor- und Nachname (letztes Wort = Nachname), wenn Android keine Teile liefert.
  static (String, String) splitName(String display) {
    final p = display.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    if (p.isEmpty) return ('', '');
    if (p.length == 1) return ('', p.first);
    return (p.sublist(0, p.length - 1).join(' '), p.last);
  }

  /// Überträgt [items]. [backend] ist für Tests ersetzbar. Gibt Zahlen und Fehlertexte zurück.
  static Future<ImportResult> run(List<ImportItem> items, ImportBackend backend, {void Function(int done, int total)? onProgress}) async {
    var created = 0, enriched = 0;
    final failed = <String>[];
    for (var i = 0; i < items.length; i++) {
      final it = items[i];
      try {
        Uint8List? photo;
        if (it.hasPhoto) photo = await backend.photoOf(it.from);
        if (it.kind == ImportKind.create) {
          var first = it.first, last = it.last;
          if (first.isEmpty && last.isEmpty && it.org.isEmpty) (first, last) = splitName(it.name);
          final card = DavContacts.buildCard(
            uid: backend.newUid(),
            first: first,
            last: last,
            org: it.org,
            displayName: it.name,
            phones: it.phones,
            emails: it.emails,
            groups: it.groups,
            note: it.note,
            birthday: it.birthday,
            addresses: it.addresses,
            urls: it.urls,
            photo: photo,
          );
          await backend.create(card);
          created++;
        } else {
          final wrote = await backend.update(it.existing!, (t) {
            var x = DavContacts.augment(t, phones: it.phones, emails: it.emails, photo: photo, note: it.note, birthday: it.birthday, addresses: it.addresses, urls: it.urls);
            if (it.groups.isNotEmpty) x = ContactGroups.rewriteCategories(x, add: it.groups.toSet());
            return x;
          });
          if (wrote) enriched++;
        }
      } on Object catch (e) {
        failed.add('${it.name}: $e');
      }
      onProgress?.call(i + 1, items.length);
    }
    return ImportResult(created, enriched, failed);
  }
}

class ImportResult {
  const ImportResult(this.created, this.enriched, this.failed);
  final int created, enriched;
  final List<String> failed;
}

/// Zugriffe, die die Übertragung braucht (in der App echt, im Test ersetzt).
abstract class ImportBackend {
  String newUid();

  /// Foto eines der Telefonbuch-Einträge, schon auf Kontaktfoto-Größe gebracht; null, wenn keins lesbar.
  Future<Uint8List?> photoOf(List<AndroidContact> from);

  /// Legt die vCard im Ziel-Adressbuch an. Wirft bei Fehlern.
  Future<void> create(String card);

  /// Ändert die vCard eines vorhandenen Kontakts; gibt zurück, ob geschrieben wurde.
  Future<bool> update(DavContact c, String Function(String) transform);
}
