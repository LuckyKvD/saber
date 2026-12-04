import 'package:material_ui/material_ui.dart';
import 'package:saber/data/tasks/dav_contacts.dart';

/// Runder Kontakt-Avatar: Foto, wenn vorhanden, sonst Initialen. Überall verwenden, wo Kontakte erscheinen.
class ContactAvatar extends StatelessWidget {
  const ContactAvatar(this.contact, {super.key, this.radius = 18});
  final DavContact contact;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final photo = contact.photo;
    return CircleAvatar(
      radius: radius,
      backgroundColor: cs.primaryContainer,
      foregroundColor: cs.onPrimaryContainer,
      backgroundImage: photo == null ? null : MemoryImage(photo),
      onBackgroundImageError: photo == null ? null : (_, _) {},
      child: photo == null ? Text(contact.initials, style: TextStyle(fontSize: radius * 0.72)) : null,
    );
  }
}
