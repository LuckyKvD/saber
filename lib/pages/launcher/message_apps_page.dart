import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/launcher/launcher_api.dart';
import 'package:saber/data/launcher/message_alert.dart';

/// Einstellungen: Für welche Apps erscheint ein Fenster mit Absender und Text, wenn eine Nachricht kommt.
class MessageAppsPage extends StatefulWidget {
  const MessageAppsPage({super.key});

  @override
  State<MessageAppsPage> createState() => _MessageAppsPageState();
}

class _MessageAppsPageState extends State<MessageAppsPage> {
  var _query = '';

  @override
  void initState() {
    super.initState();
    LauncherApi.messageApps.addListener(_changed);
    LauncherApi.apps.addListener(_changed);
  }

  @override
  void dispose() {
    LauncherApi.messageApps.removeListener(_changed);
    LauncherApi.apps.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final chosen = LauncherApi.messageApps.value;
    final seen = <String>{};
    final all = [for (final a in LauncherApi.apps.value) if (seen.add(a.package)) a];
    final q = _query.trim().toLowerCase();
    final shown = [
      for (final a in all)
        if (q.isEmpty || a.label.toLowerCase().contains(q)) a,
    ]..sort((x, y) {
        final c = (chosen.contains(y.package) ? 1 : 0).compareTo(chosen.contains(x.package) ? 1 : 0);
        return c != 0 ? c : x.label.toLowerCase().compareTo(y.label.toLowerCase());
      });
    return Scaffold(
      appBar: AppBar(title: const Text('Nachrichten-Fenster')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Text(
              'Für angehakte Apps zeigt Feder bei einer neuen Nachricht ein Fenster mit Absender und Text, solange Feder offen ist '
              '(auch auf dem Startbildschirm). Dafür liest Feder die Benachrichtigung dieser Apps. Der Inhalt bleibt im Arbeitsspeicher, '
              'wird nirgends gespeichert und nicht gesendet. Nicht angehakte Apps werden weiter nur gezählt. Standard: alles aus.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
            child: TextField(contextMenuBuilder: federContextMenu, 
              key: const Key('message-apps-search'),
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Apps suchen', border: OutlineInputBorder(), isDense: true),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: shown.length,
              itemBuilder: (context, i) {
                final a = shown[i];
                return CheckboxListTile(
                  key: Key('message-app-${a.package}'),
                  dense: true,
                  value: chosen.contains(a.package),
                  title: Text(a.label),
                  subtitle: Text(a.package, style: Theme.of(context).textTheme.bodySmall),
                  onChanged: (_) => LauncherApi.setMessageApps(MessageApps.toggled(chosen, a.package)),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
