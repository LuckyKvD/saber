import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saber/pages/import/pim_import_page.dart';

/// Dateien, die Feder selbst übernimmt (Termine, Kontakte) oder gezielt an eine
/// gewählte App weitergibt (Wallet-Karten).
abstract class SpecialFiles {
  static const _channel = MethodChannel('de.luckykvd.feder/extfile');

  static const _byMime = {
    'text/calendar': 'ics',
    'text/x-vcalendar': 'ics',
    'text/vcard': 'vcf',
    'text/x-vcard': 'vcf',
    'application/vnd.apple.pkpass': 'pkpass',
    'application/vnd.apple.pkpasses': 'pkpasses',
  };

  /// `ics`, `vcf`, `pkpass`, `pkpasses` oder `null`.
  static String? kind(String name, [String? mime]) {
    final ext = name.substring(name.lastIndexOf('.') + 1).toLowerCase();
    if (ext == 'ics' || ext == 'vcs') return 'ics';
    if (ext == 'vcf' || ext == 'pkpass' || ext == 'pkpasses') return ext;
    return _byMime[mime?.split(';').first.trim().toLowerCase()];
  }

  static bool handles(String name, [String? mime]) => kind(name, mime) != null;

  static Future<void> open(BuildContext context, String name, Uint8List bytes, {String? mime}) async {
    final k = kind(name, mime);
    if (k == null) return;
    if (k == 'ics' || k == 'vcf') {
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PimImportPage(name: name, bytes: bytes, contacts: k == 'vcf')));
      return;
    }
    await _wallet(context, name, bytes, k);
  }

  /// Jedes Mal wählen lassen: keine feste Wallet-App.
  static Future<void> _wallet(BuildContext context, String name, Uint8List bytes, String k) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final how = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (context) => SimpleDialog(
        title: const Text('Wallet-Karte'),
        children: [
          ListTile(
            key: const Key('wallet-open'),
            leading: const Icon(Icons.open_in_new),
            title: const Text('Öffnen mit …'),
            subtitle: const Text('Wallet-App auswählen'),
            onTap: () => Navigator.pop(context, false),
          ),
          ListTile(
            key: const Key('wallet-send'),
            leading: const Icon(Icons.share),
            title: const Text('Senden an …'),
            subtitle: const Text('Falls deine App oben fehlt'),
            onTap: () => Navigator.pop(context, true),
          ),
        ],
      ),
    );
    if (how == null) return;
    try {
      final dir = Directory('${(await getTemporaryDirectory()).path}/pass');
      if (dir.existsSync()) await dir.delete(recursive: true);
      await dir.create(recursive: true);
      var safe = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      if (!safe.toLowerCase().endsWith('.$k')) safe = '$safe.$k';
      final file = await File('${dir.path}/$safe').writeAsBytes(bytes, flush: true);
      await _channel.invokeMethod<void>('handOver', {'path': file.path, 'mime': 'application/vnd.apple.$k', 'send': how});
    } on Object {
      messenger?.showSnackBar(const SnackBar(content: Text('Die Karte ließ sich nicht übergeben.')));
    }
  }
}
