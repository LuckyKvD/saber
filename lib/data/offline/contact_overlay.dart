import 'package:saber/data/offline/offline_queue.dart';
import 'package:saber/data/tasks/dav_contacts.dart';

/// Legt vorgemerkte Kontakt-Änderungen über den zuletzt bekannten Serverstand eines Adressbuchs,
/// damit man sie sofort sieht. Abgelehnte Änderungen werden ignoriert.
abstract class ContactOverlay {
  /// Adresse für einen nur lokal vorgemerkten Kontakt.
  static String localHref(String uid) => 'offline:$uid';

  static bool isLocalHref(String? href) => href != null && href.startsWith('offline:');

  static List<DavContact> apply(List<DavContact> contacts, List<OfflineOp> ops, {required String bookUrl}) {
    var out = [...contacts];
    for (final op in ops) {
      if (op.rejected || !op.kind.startsWith('contact.')) continue;
      final d = op.data;
      switch (op.kind) {
        case 'contact.create':
          if (d['book'] != bookUrl) break;
          final uid = d['uid'] as String;
          if (out.any((c) => c.uid == uid)) break; // schon angekommen
          out.add(
            DavContact(
              uid: uid,
              name: (d['name'] as String?) ?? '',
              phones: [
                for (final p in (d['phones'] as List?) ?? const [])
                  if (p is List && p.length == 2) DavPhone('${p[0]}', '${p[1]}'),
              ],
              emails: [for (final e in (d['emails'] as List?) ?? const []) '$e'],
              birthday: (d['bday'] as String?) ?? '',
              addresses: [
                for (final a in (d['adr'] as List?) ?? const [])
                  if (a is List) [for (final x in a) '$x'],
              ],
              urls: [for (final u in (d['urls'] as List?) ?? const []) '$u'],
              extra: [
                for (final k in const ['org', 'note'])
                  if (d[k] is String && (d[k] as String).isNotEmpty) d[k] as String,
              ],
              href: localHref(uid),
              pending: true,
            ),
          );
        case 'contact.update':
          final href = d['href'] as String;
          out = [
            for (final c in out)
              if (c.href != href)
                c
              else
                c.copyWith(
                  name: (d['name'] as String?) ?? c.name,
                  phones: [
                    for (final p in (d['phones'] as List?) ?? const [])
                      if (p is List && p.length == 2) DavPhone('${p[0]}', '${p[1]}'),
                  ],
                  emails: [for (final e in (d['emails'] as List?) ?? const []) '$e'],
                  birthday: d['bday'] as String?,
                  addresses: d['adr'] is List
                      ? [
                          for (final a in d['adr'] as List)
                            if (a is List) [for (final x in a) '$x'],
                        ]
                      : null,
                  urls: d.containsKey('url') ? [if ((d['url'] as String).trim().isNotEmpty) d['url'] as String] : null,
                  clearPhoto: d['rp'] == 1,
                  pending: true,
                ),
          ];
        case 'contact.delete':
          final href = d['href'] as String;
          out = [for (final c in out) if (c.href != href) c];
      }
    }
    return out;
  }
}
