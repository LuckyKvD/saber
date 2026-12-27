import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/kino/parliaments.dart';
import 'package:saber/data/kino/sport_channels.dart';
import 'package:saber/data/kino/stream_list.dart';
import 'package:saber/data/data_saver.dart';
import 'package:saber/data/net/net_policy.dart';
import 'package:saber/pages/browser/feder_browser.dart';
import 'package:saber/pages/kino/kino_player_page.dart';

/// Rubrik „Parlamente“ unter der Senderliste.
class ParliamentSection extends StatelessWidget {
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

  static KinoFile fileOf(Station p, [StationList? list]) {
    final l = list ?? Parliaments.list;
    return KinoFile(rel: '${l.relPrefix}${p.name}', uri: l.urlOf(p), size: 0, modified: 0);
  }

  @override
  Widget build(BuildContext context) => StationSection(
    list: Parliaments.list,
    expansionKey: 'parliaments',
    keys: 'parl',
    title: 'Parlamente',
    icon: Icons.account_balance,
    hint: 'Bild gibt es nur während der Sitzungen. Adressen können sich ändern.',
    groups: Parliaments.groups,
    subtitle: (p) => p.kind == StationKind.hls ? 'Stream' : 'Webseite',
  );
}

/// Rubrik „Sport“ unter den Parlamenten.
class SportSection extends StatelessWidget {
  const SportSection({super.key});

  @override
  Widget build(BuildContext context) => StationSection(
    list: SportChannels.list,
    expansionKey: 'sport',
    keys: 'sport',
    title: 'Sport',
    icon: Icons.sports,
    hint: 'Kostenlose Sender, meist auf Englisch. Einzelne können ausfallen oder in deiner Region gesperrt sein.',
    subtitle: (p) => p.group,
  );
}

/// Aufklappbare Liste fester Übertragungen: abspielen, Ausweichadresse, Adresse ändern.
class StationSection extends StatefulWidget {
  const StationSection({super.key, required this.list, required this.expansionKey, required this.keys, required this.title, required this.icon, required this.hint, required this.subtitle, this.groups});

  final StationList list;
  final String expansionKey, keys, title, hint;
  final IconData icon;
  final String Function(Station) subtitle;

  /// Zwischenüberschriften; ohne sie erscheint die Liste am Stück.
  final List<String>? groups;

  @override
  State<StationSection> createState() => _StationSectionState();
}

class _StationSectionState extends State<StationSection> {
  StationList get _list => widget.list;

  Future<void> _open(Station p) => p.kind == StationKind.hls
      ? ParliamentSection.play(context, ParliamentSection.fileOf(p, _list), p.name)
      : ParliamentSection.openWeb(context, _list.urlOf(p));

  Future<void> _edit(Station p) async {
    final k = widget.keys;
    final url = TextEditingController(text: _list.urlOf(p));
    final result = await showDialog<String>(
      context: context,
      useRootNavigator: false,
      builder: (d) => AlertDialog(
        title: Text(p.name),
        content: TextField(contextMenuBuilder: federContextMenu, key: Key('$k-url'), controller: url, keyboardType: TextInputType.url, minLines: 1, maxLines: 3, decoration: const InputDecoration(labelText: 'Adresse (https://…)')),
        actions: [
          if (_list.changed(p)) TextButton(key: Key('$k-reset'), onPressed: () => Navigator.pop(d, ''), child: const Text('Zurücksetzen')),
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Abbrechen')),
          FilledButton(key: Key('$k-save'), onPressed: () => Navigator.pop(d, url.text), child: const Text('Speichern')),
        ],
      ),
    );
    if (result == null || !mounted) return;
    if (!_list.setUrl(p, result)) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Eine https-Adresse ist nötig.')));
    }
    setState(() {});
  }

  Widget _tile(Station p) {
    final k = widget.keys;
    return ListTile(
      key: Key('$k-${p.name}'),
      leading: Icon(p.kind == StationKind.hls ? Icons.play_circle_outline : Icons.public),
      title: Text(p.name),
      subtitle: Text(widget.subtitle(p)),
      onTap: () => unawaited(_open(p)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (p.alt case final alt?)
            IconButton(key: Key('$k-alt-${p.name}'), tooltip: 'Andere Adresse', icon: const Icon(Icons.alt_route), onPressed: () => unawaited(ParliamentSection.openWeb(context, alt))),
          IconButton(key: Key('$k-edit-${p.name}'), tooltip: 'Adresse ändern', icon: const Icon(Icons.edit_outlined), onPressed: () => unawaited(_edit(p))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return ExpansionTile(
      key: Key(widget.expansionKey),
      leading: Icon(widget.icon),
      title: Text(widget.title),
      children: [
        Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 4), child: Text(widget.hint, style: theme.bodySmall)),
        if (widget.groups case final groups?)
          for (final g in groups) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Align(alignment: Alignment.centerLeft, child: Text(g, style: theme.titleSmall)),
            ),
            for (final p in _list.all.where((p) => p.group == g)) _tile(p),
          ]
        else
          for (final p in _list.all) _tile(p),
      ],
    );
  }
}
