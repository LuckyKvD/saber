import 'package:material_ui/material_ui.dart';
import 'package:saber/components/tasks/new_contact_dialog.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/pages/home/contact_sync_page.dart';
import 'package:saber/pages/home/contacts_page.dart';
import 'package:saber/pages/home/duplicate_contacts_page.dart';

/// Kontaktverwaltung als Teil des Reiters „Organizer“. Der zuletzt geladene Stand bleibt im Speicher,
/// damit die Liste beim Wechsel sofort da ist; die Seite lädt danach selbst nach.
class ContactsHost extends StatefulWidget {
  const ContactsHost({super.key});

  /// Letzter Stand dieser Sitzung.
  static List<DavContact> cache = const [];

  /// Lädt alle Kontakte aus allen Nextcloud-Adressbüchern.
  static Future<List<DavContact>> load() async {
    final reason = NextcloudDav.notReadyReason();
    if (reason != null) throw StateError(reason);
    final all = <DavContact>[];
    for (final b in await NextcloudDav.fetchCollections(NcKind.contact)) {
      all.addAll(await NextcloudDav.fetchContacts(b));
    }
    all.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return cache = all;
  }

  @override
  State<ContactsHost> createState() => _ContactsHostState();
}

class _ContactsHostState extends State<ContactsHost> {
  @override
  Widget build(BuildContext context) {
    return ContactsPage(
      key: const Key('organizer-contacts'),
      initial: ContactsHost.cache,
      reload: ContactsHost.load,
      onNew: () async {
        await showNewContactDialog(context);
      },
      onDuplicates: () async {
        await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DuplicateContactsPage(initial: ContactsHost.cache, reload: ContactsHost.load)));
      },
      onSync: () async {
        await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ContactSyncPage(nextcloud: ContactsHost.cache, reload: ContactsHost.load)));
      },
    );
  }
}
