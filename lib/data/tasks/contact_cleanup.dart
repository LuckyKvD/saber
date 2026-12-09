import 'package:saber/data/android_contacts.dart';
import 'package:saber/data/tasks/contact_sync_diff.dart';
import 'package:saber/data/tasks/dav_contacts.dart';

/// Wie gut ein Android-Kontakt in Nextcloud abgedeckt ist.
enum CleanupState {
  /// Gleiche Person in Nextcloud, alle Nummern, E-Mails und das Foto sind dort auch vorhanden.
  covered,

  /// Person ist in Nextcloud, aber es fehlen Nummern, E-Mail-Adressen oder das Foto.
  partial,

  /// Person gibt es in Nextcloud nicht.
  missing,
}

/// Die Kontakte eines Google- oder Samsung-Kontos und ihr Stand gegenüber Nextcloud.
class CleanupGroup {
  CleanupGroup(this.type, this.account, this.label, this.covered, this.partial, this.missing);
  final String type;
  final String account;
  final String label;
  final List<AndroidContact> covered, partial, missing;

  int get total => covered.length + partial.length + missing.length;
  List<AndroidContact> get all => [...covered, ...partial, ...missing];
}

/// Plan für das endgültige Auflösen von Google-/Samsung-Kontakten.
/// Es wird nur geplant; gelöscht wird erst nach Sicherung und Bestätigung in der Oberfläche.
abstract class ContactCleanup {
  static List<CleanupGroup> plan(List<AndroidContact> android, List<DavContact> nextcloud) {
    // Nextcloud je Personenschlüssel: Nummern, E-Mails, Foto.
    final phones = <String, Set<String>>{};
    final mails = <String, Set<String>>{};
    final photo = <String, bool>{};
    final bdays = <String, String>{};
    final adrs = <String, bool>{};
    for (final c in nextcloud) {
      final i = ContactSyncDiff.fromDav(c);
      final k = ContactSyncDiff.keyOf(i);
      if (k == null) continue;
      (phones[k] ??= {}).addAll(i.phoneKeys);
      (mails[k] ??= {}).addAll(i.mailKeys);
      photo[k] = (photo[k] ?? false) || i.hasPhoto;
      if (i.birthday.isNotEmpty) bdays[k] = i.birthday;
      adrs[k] = (adrs[k] ?? false) || i.hasAddress;
    }
    final groups = <String, List<AndroidContact>>{};
    for (final c in android) {
      if (!AndroidContacts.deletable(c.type)) continue;
      groups.putIfAbsent(c.sourceKey, () => []).add(c);
    }
    final out = <CleanupGroup>[];
    for (final e in groups.entries) {
      final covered = <AndroidContact>[], partial = <AndroidContact>[], missing = <AndroidContact>[];
      for (final c in e.value) {
        switch (stateOf(c, phones: phones, mails: mails, photo: photo, birthdays: bdays, addresses: adrs)) {
          case CleanupState.covered:
            covered.add(c);
          case CleanupState.partial:
            partial.add(c);
          case CleanupState.missing:
            missing.add(c);
        }
      }
      final first = e.value.first;
      out.add(CleanupGroup(first.type, first.account, AndroidContacts.label(first.type, first.account), covered, partial, missing));
    }
    out.sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
    return out;
  }

  static CleanupState stateOf(AndroidContact c, {required Map<String, Set<String>> phones, required Map<String, Set<String>> mails, required Map<String, bool> photo, Map<String, String> birthdays = const {}, Map<String, bool> addresses = const {}}) {
    final i = ContactSyncDiff.fromAndroid(c);
    final k = ContactSyncDiff.keyOf(i);
    if (k == null || !phones.containsKey(k)) return CleanupState.missing;
    final ok = phones[k]!.containsAll(i.phoneKeys) &&
        mails[k]!.containsAll(i.mailKeys) &&
        (!i.hasPhoto || (photo[k] ?? false)) &&
        (i.birthday.isEmpty || birthdays.containsKey(k)) &&
        (!i.hasAddress || (addresses[k] ?? false));
    return ok ? CleanupState.covered : CleanupState.partial;
  }
}
