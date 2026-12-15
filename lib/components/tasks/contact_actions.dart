import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/tasks/new_contact_dialog.dart';
import 'package:saber/data/offline/contact_overlay.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tasks/contact_duplicates.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

/// Kontakt ändern (Dialog). `null` = abgebrochen.
Future<NewContactResult?> editContact(BuildContext context, DavContact c) async {
  if (ContactOverlay.isLocalHref(c.href)) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Dieser Kontakt wartet noch auf die Übertragung und kann erst danach geändert werden.')));
    return null;
  }
  final r = await showEditContactDialog(context, c);
  if (r == null) return null;
  final favs = stows.dashFavContacts.value;
  if (r.favorite && !favs.contains(c.uid)) stows.dashFavContacts.value = [...favs, c.uid];
  if (!r.favorite && favs.contains(c.uid)) stows.dashFavContacts.value = [for (final u in favs) if (u != c.uid) u];
  return r;
}

/// Kontakt nach Rückfrage in Nextcloud löschen. `true` = gelöscht.
Future<bool> deleteContact(BuildContext context, DavContact c) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final ok = await showDialog<bool>(useRootNavigator: false, 
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Kontakt löschen?'),
      content: Text('„${c.name}“ wird im Nextcloud-Adressbuch gelöscht und verschwindet auch auf deinen anderen Geräten. Das lässt sich nicht rückgängig machen.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
        FilledButton(key: const Key('contact-delete-confirm'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Löschen')),
      ],
    ),
  );
  if (ok != true) return false;
  try {
    await NextcloudDav.deleteContact(c);
    stows.dashFavContacts.value = [for (final u in stows.dashFavContacts.value) if (u != c.uid) u];
    return true;
  } on Object catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text('Löschen fehlgeschlagen: $e')));
    return false;
  }
}

/// Doppelte zusammenführen: [keep] bekommt fehlende Nummern, E-Mail und Foto der [others], danach
/// werden die [others] im Adressbuch gelöscht. Wirft bei Fehlern (dann ist nichts gelöscht, solange
/// schon das Ändern des Haupteintrags scheitert).
Future<void> mergeContacts(DavContact keep, List<DavContact> others, {bool takePhones = true}) async {
  final d = DavContacts.detail(await NextcloudDav.fetchContactCard(keep));
  final extra = takePhones ? ContactDuplicates.extraPhones(keep, others) : const <DavPhone>[];
  final email = d.email.isNotEmpty ? d.email : (others.expand((o) => o.emails).firstOrNull ?? '');
  final photo = keep.photo == null ? others.map((o) => o.photo).whereType<Uint8List>().firstOrNull : null;
  await NextcloudDav.updateContact(
    keep,
    firstName: d.first,
    lastName: d.last,
    organization: d.org,
    phones: [...d.phones, ...extra],
    email: email,
    note: d.note,
    photo: photo,
  );
  for (final o in others) {
    await NextcloudDav.deleteContact(o);
    stows.dashFavContacts.value = [for (final u in stows.dashFavContacts.value) if (u != o.uid) u];
  }
}

enum ContactAction { edit, delete }

/// ⋮-Menü „Bearbeiten / Löschen“ für Kontaktzeilen.
class ContactMenuButton extends StatelessWidget {
  const ContactMenuButton({super.key, required this.onSelected});

  final ValueChanged<ContactAction> onSelected;

  @override
  Widget build(BuildContext context) => PopupMenuButton<ContactAction>(
    key: const Key('contact-menu'),
    tooltip: 'Kontakt bearbeiten oder löschen',
    icon: const Icon(Icons.more_vert, size: 20),
    onSelected: onSelected,
    itemBuilder: (_) => const [
      PopupMenuItem(value: ContactAction.edit, child: Text('Bearbeiten …')),
      PopupMenuItem(value: ContactAction.delete, child: Text('Löschen …')),
    ],
  );
}
