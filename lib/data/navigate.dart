import 'package:logging/logging.dart';
import 'package:url_launcher/url_launcher.dart';

final _log = Logger('Navigation');

/// Startet die Navigation zu [place] (Google Maps; sonst die Standard-Karten-App).
/// Fehler bleiben still, damit nichts an der Karten-App scheitert. Gibt zurück, ob etwas startete.
Future<bool> navigateTo(String place) async {
  final p = place.trim();
  if (p.isEmpty) return false;
  final q = Uri.encodeComponent(p);
  try {
    if (await launchUrl(Uri.parse('google.navigation:q=$q'), mode: LaunchMode.externalApplication)) return true;
    return await launchUrl(Uri.parse('geo:0,0?q=$q'), mode: LaunchMode.externalApplication);
  } on Object catch (e) {
    _log.warning('Navigation nicht gestartet: $e');
    return false;
  }
}
