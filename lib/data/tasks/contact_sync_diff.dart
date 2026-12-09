import 'package:saber/data/android_contacts.dart';
import 'package:saber/data/tasks/contact_duplicates.dart';
import 'package:saber/data/tasks/dav_contacts.dart';

/// Eine Kontaktquelle im Vergleich: das Nextcloud-Adressbuch oder ein Android-Konto.
class SyncSource {
  const SyncSource(this.id, this.label, this.count);
  static const nextcloud = 'nc';
  final String id;
  final String label;
  final int count;
}

/// Ein Kontakt in einer Quelle, vereinheitlicht für den Vergleich.
class SyncItem {
  const SyncItem({required this.source, required this.name, required this.phones, required this.emails, required this.hasPhoto, required this.groups, this.birthday = '', this.hasAddress = false});
  final String source;
  final String name;
  final List<String> phones;
  final List<String> emails;
  final bool hasPhoto;
  final List<String> groups;

  /// Geburtstag `JJJJ-MM-TT` oder `--MM-TT`; leer = keiner.
  final String birthday;
  final bool hasAddress;

  /// Monat und Tag (`MM-TT`), unabhängig vom Jahr; leer ohne Geburtstag.
  String get birthdayMd => birthday.length >= 5 ? birthday.substring(birthday.length - 5) : '';

  /// Jahr, wenn bekannt.
  String get birthdayYear => birthday.startsWith('--') || birthday.length < 10 ? '' : birthday.substring(0, 4);

  Set<String> get phoneKeys => {for (final p in phones) ContactDuplicates.phoneKey(p) ?? p.replaceAll(RegExp(r'\s'), '')};
  Set<String> get mailKeys => {for (final m in emails) ContactDuplicates.emailKey(m) ?? m.trim().toLowerCase()};
}

/// Eine Person über alle Quellen: wo sie vorkommt und worin sich die Quellen unterscheiden.
class SyncRow {
  SyncRow(this.name, this.items, this.sources, this.diffs);
  final String name;
  final List<SyncItem> items;
  final List<String> sources;

  /// Lesbare Unterschiede, leer = überall gleich.
  final List<String> diffs;

  bool get inSync => diffs.isEmpty;
  bool get missingSomewhere => diffs.any((d) => d.startsWith('Fehlt in'));
}

/// Vergleicht Nextcloud-Kontakte mit den Android-Konten. Die Zuordnung läuft über den Namen
/// (Reihenfolge, Komma, Umlaute egal); namenlose Kontakte über ihre erste Nummer.
abstract class ContactSyncDiff {
  static SyncItem fromDav(DavContact c) => SyncItem(
    source: SyncSource.nextcloud,
    name: c.name,
    phones: [for (final p in c.phones) p.number],
    emails: c.emails,
    hasPhoto: c.photo != null,
    groups: [for (final g in c.categories) if (!DavContact.favMarkers.contains(g.trim().toLowerCase())) g],
    birthday: c.birthday,
    hasAddress: c.addresses.isNotEmpty,
  );

  /// Gruppen, die Android-Konten von selbst anlegen und die keine echten Gruppen sind.
  static const _systemGroups = {'my contacts', 'meine kontakte', 'starred in android', 'favorites', 'favoriten', 'starred'};

  /// Gruppen ohne die von Android selbst angelegten.
  static List<String> userGroups(Iterable<String> groups) => [for (final g in groups) if (g.trim().isNotEmpty && !_systemGroups.contains(g.trim().toLowerCase())) g.trim()];

  static SyncItem fromAndroid(AndroidContact c) => SyncItem(
    source: c.sourceKey,
    name: c.shownName,
    phones: [for (final p in c.phones) p.number],
    emails: c.emails,
    hasPhoto: c.hasPhoto,
    groups: userGroups(c.groups),
    birthday: c.birthday.trim(),
    hasAddress: c.addresses.isNotEmpty,
  );

  /// Schlüssel, über den Kontakte verschiedener Quellen derselben Person zugeordnet werden.
  static String? keyOf(SyncItem i) => _key(i);

  static String? _key(SyncItem i) {
    final n = ContactDuplicates.nameKey(i.name);
    if (n != null) return 'n:$n';
    final p = i.phoneKeys.firstOrNull;
    return p == null ? null : 't:$p';
  }

  static bool _same(Iterable<Set<String>> sets) {
    final l = sets.toList();
    return l.every((e) => e.length == l.first.length && e.containsAll(l.first));
  }

  /// [sources]: die ausgewählten Quellen (Schlüssel wie [SyncItem.source], `nc` für Nextcloud).
  static List<SyncRow> compare(List<SyncItem> all, List<String> sources, {Map<String, String> labels = const {}}) {
    final chosen = all.where((i) => sources.contains(i.source));
    final byKey = <String, List<SyncItem>>{};
    var anon = 0;
    for (final i in chosen) {
      byKey.putIfAbsent(_key(i) ?? 'x:${anon++}', () => []).add(i);
    }
    String label(String s) => labels[s] ?? (s == SyncSource.nextcloud ? 'Nextcloud' : s);
    final rows = <SyncRow>[];
    for (final items in byKey.values) {
      final present = {for (final i in items) i.source};
      final diffs = <String>[];
      final missing = [for (final s in sources) if (!present.contains(s)) label(s)];
      if (missing.isNotEmpty) diffs.add('Fehlt in ${missing.join(', ')}');
      // Je Quelle zusammenfassen (mehrere Einträge einer Quelle zählen als ein Kontakt).
      final perSource = <String, List<SyncItem>>{};
      for (final i in items) {
        perSource.putIfAbsent(i.source, () => []).add(i);
      }
      if (perSource.values.any((l) => l.length > 1)) diffs.add('Mehrfach in ${[for (final e in perSource.entries) if (e.value.length > 1) label(e.key)].join(', ')}');
      if (perSource.length > 1) {
        Set<String> union(List<SyncItem> l, Set<String> Function(SyncItem) f) => {for (final i in l) ...f(i)};
        if (!_same(perSource.values.map((l) => union(l, (i) => i.phoneKeys)))) diffs.add('Nummern weichen ab');
        if (!_same(perSource.values.map((l) => union(l, (i) => i.mailKeys)))) diffs.add('E-Mail-Adressen weichen ab');
        final photos = {for (final e in perSource.entries) e.key: e.value.any((i) => i.hasPhoto)};
        if (photos.values.toSet().length > 1) diffs.add('Foto nur in ${[for (final e in photos.entries) if (e.value) label(e.key)].join(', ')}');
        final names = {for (final e in perSource.entries) e.value.first.name.trim()};
        if (names.length > 1) diffs.add('Schreibweise des Namens weicht ab');
        // Geburtstag: verglichen werden Monat und Tag; das Jahr nur, wenn beide Seiten eines kennen.
        final bd = {for (final e in perSource.entries) e.key: e.value.map((i) => i).firstWhere((i) => i.birthday.isNotEmpty, orElse: () => e.value.first)};
        final withBd = {for (final e in bd.entries) if (e.value.birthday.isNotEmpty) e.key: e.value};
        if (withBd.isNotEmpty) {
          if (withBd.length < perSource.length) {
            diffs.add('Geburtstag nur in ${[for (final k in withBd.keys) label(k)].join(', ')}');
          } else if (withBd.values.map((i) => i.birthdayMd).toSet().length > 1) {
            diffs.add('Geburtstag weicht ab');
          } else {
            final years = {for (final i in withBd.values) if (i.birthdayYear.isNotEmpty) i.birthdayYear};
            if (years.length > 1) diffs.add('Geburtsjahr weicht ab');
          }
        }
        final groupSets = perSource.values.map((l) => {for (final i in l) for (final g in i.groups) g.trim().toLowerCase()});
        if (!_same(groupSets)) diffs.add('Gruppen weichen ab');
      }
      final shown = items.map((i) => i.name).firstWhere((n) => n.trim().isNotEmpty, orElse: () => items.first.phones.firstOrNull ?? '(ohne Namen)');
      rows.add(SyncRow(shown, items, [for (final s in sources) if (present.contains(s)) s], diffs));
    }
    rows.sort((a, b) {
      final c = (a.inSync ? 1 : 0).compareTo(b.inSync ? 1 : 0);
      return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return rows;
  }
}
