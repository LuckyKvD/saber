import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/kino/parliaments.dart';
import 'package:saber/data/data_saver.dart';
import 'package:saber/data/net/net_policy.dart';
import 'package:saber/pages/browser/feder_browser.dart';
import 'package:saber/pages/kino/kino_player_page.dart';

/// Rubrik „Parlamente“ unter der Senderliste.
class ParliamentSection extends StatefulWidget {
  const ParliamentSection({super.key});

  /// Datensparen und Netzregeln vor dem Öffnen einer Seite; in Tests austauschbar.
  static Future<String?> Function() gate = () async => DataSaver.blockMessage('Dieser Beitrag') ?? await NetPolicy.gate('Dieser Beitrag');

  /// Öffnet den Stream; in Tests austauschbar.
  static Future<void> Function(BuildContext, KinoFile, String) play = (context, file, title) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => KinoPlayerPage(file: file, title: title)));
  };

  static Future<void> openWeb(BuildContext context, String url) async {
    final why = await gate();
    if (!context.mounted) return;
    if (why != null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(why)));
      return;
    }
    await Navigator.of(context).push(federBrowserRoute(Uri.parse(url)));
  }

  static KinoFile fileOf(Parliament p) => KinoFile(rel: '${Parliament.relPrefix}${p.name}', uri: Parliaments.urlOf(p), size: 0, modified: 0);

  @override
  State<ParliamentSection> createState() => _ParliamentSectionState();
}

class _ParliamentSectionState extends State<ParliamentSection> {
  Future<void> _open(Parliament p) => p.kind == ParliamentKind.hls
      ? ParliamentSection.play(context, ParliamentSection.fileOf(p), p.name)
      : ParliamentSection.openWeb(context, Parliaments.urlOf(p));

  Future<void> _edit(Parliament p) async {
    final url = TextEditingController(text: Parliaments.urlOf(p));
    final result = await showDialog<String>(
      context: context,
      useRootNavigator: false,
      builder: (d) => AlertDialog(
        title: Text(p.name),
        content: TextField(contextMenuBuilder: federContextMenu, key: const Key('parl-url'), controller: url, keyboardType: TextInputType.url, minLines: 1, maxLines: 3, decoration: const InputDecoration(labelText: 'Adresse (https://…)')),
        actions: [
          if (Parliaments.changed(p)) TextButton(key: const Key('parl-reset'), onPressed: () => Navigator.pop(d, ''), child: const Text('Zurücksetzen')),
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Abbrechen')),
          FilledButton(key: const Key('parl-save'), onPressed: () => Navigator.pop(d, url.text), child: const Text('Speichern')),
        ],
      ),
    );
    if (result == null || !mounted) return;
    if (!Parliaments.setUrl(p, result)) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Eine https-Adresse ist nötig.')));
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    return ExpansionTile(
      key: const Key('parliaments'),
      leading: const Icon(Icons.account_balance),
      title: const Text('Parlamente'),
      children: [
        Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 4), child: Text('Bild gibt es nur während der Sitzungen. Adressen können sich ändern.', style: small)),
        for (final g in Parliaments.groups) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Align(alignment: Alignment.centerLeft, child: Text(g, style: Theme.of(context).textTheme.titleSmall)),
          ),
          for (final p in Parliaments.all.where((p) => p.group == g))
            ListTile(
              key: Key('parl-${p.name}'),
              leading: Icon(p.kind == ParliamentKind.hls ? Icons.play_circle_outline : Icons.public),
              title: Text(p.name),
              subtitle: Text(p.kind == ParliamentKind.hls ? 'Stream' : 'Webseite'),
              onTap: () => unawaited(_open(p)),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (p.alt case final alt?)
                    IconButton(key: Key('parl-alt-${p.name}'), tooltip: 'Andere Adresse', icon: const Icon(Icons.alt_route), onPressed: () => unawaited(ParliamentSection.openWeb(context, alt))),
                  IconButton(key: Key('parl-edit-${p.name}'), tooltip: 'Adresse ändern', icon: const Icon(Icons.edit_outlined), onPressed: () => unawaited(_edit(p))),
                ],
              ),
            ),
        ],
      ],
    );
  }
}
