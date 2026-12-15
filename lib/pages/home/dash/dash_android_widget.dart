import 'package:saber/components/theming/feder_context_menu.dart';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/dash/dash_defaults.dart';
import 'package:saber/data/dash/dash_layout.dart';
import 'package:saber/data/launcher/launcher_api.dart';
import 'package:saber/data/launcher/widget_host_api.dart';
import 'package:saber/pages/home/dash/dash_host.dart';
import 'package:saber/pages/home/dash/dash_registry.dart';

/// Kachel „Android-Widget“: zeigt ein Widget einer anderen App. Die Auswahl macht [pickHostWidget],
/// das beim Hinzufügen aufgerufen wird; die Widget-ID steht in den Einstellungen der Kachel.
void registerDashAndroidWidget() {
  DashRegistry.register(
    const DashWidgetType(
      id: DashTypes.androidWidget,
      name: 'Android-Widget',
      description: 'Ein Widget einer anderen App (Wetter, Musik, Smart Home ...). Nur auf diesem Gerät.',
      icon: Icons.widgets_outlined,
      minW: 1,
      minH: 1,
      defW: 4,
      defH: 3,
      maxW: 12,
      maxH: 14,
      builder: _build,
    ),
  );
}

/// Schlüssel der Widget-ID in den Einstellungen der Kachel.
const androidWidgetIdKey = 'appWidgetId';
const androidWidgetLabelKey = 'label';

int? androidWidgetId(DashItem it) => (it.settings[androidWidgetIdKey] as num?)?.toInt();

Widget _build(BuildContext context, DashHost host, DashItem item, DashSize size) =>
    AndroidWidgetTile(key: ValueKey('android-widget-${item.id}'), item: item, editing: host.editing);

class AndroidWidgetTile extends StatelessWidget {
  const AndroidWidgetTile({super.key, required this.item, required this.editing});

  final DashItem item;
  final bool editing;

  @override
  Widget build(BuildContext context) {
    final id = androidWidgetId(item);
    if (id == null || !LauncherApi.supported) {
      return _Note(text: id == null ? 'Kein Widget gewählt' : 'Widgets anderer Apps gibt es nur auf Android');
    }
    return FutureBuilder<bool>(
      future: WidgetHostApi.isValid(id),
      builder: (context, snap) {
        if (snap.data == false) {
          return _Note(text: '${item.settings[androidWidgetLabelKey] ?? 'Widget'} ist nicht mehr verfügbar. Bitte entfernen und neu hinzufügen.');
        }
        if (snap.data == null) return const SizedBox.shrink();
        // Im Bearbeiten-Modus fängt eine Fläche die Berührungen ab, damit Verschieben und Größe ändern gehen.
        return AbsorbPointer(
          absorbing: editing,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: AndroidView(
              key: ValueKey('android-view-$id'),
              viewType: 'feder/appwidget',
              creationParams: {'id': id},
              creationParamsCodec: const StandardMessageCodec(),
              gestureRecognizers: editing ? const {} : null,
            ),
          ),
        );
      },
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: Center(
      child: Padding(padding: const EdgeInsets.all(12), child: Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall)),
    ),
  );
}

/// Auswahl eines installierten Widgets; gibt es samt neuer Widget-ID zurück, null bei Abbruch.
Future<({HostWidgetInfo info, int id})?> pickHostWidget(BuildContext context) async {
  final info = await Navigator.of(context).push<HostWidgetInfo>(MaterialPageRoute(builder: (_) => const HostWidgetPickerPage()));
  if (info == null) return null;
  final id = await WidgetHostApi.bind(info);
  if (id == null) return null;
  return (info: info, id: id);
}

class HostWidgetPickerPage extends StatefulWidget {
  const HostWidgetPickerPage({super.key});

  @override
  State<HostWidgetPickerPage> createState() => _HostWidgetPickerPageState();
}

class _HostWidgetPickerPageState extends State<HostWidgetPickerPage> {
  late final Future<List<HostWidgetInfo>> _all = WidgetHostApi.list();
  var _query = '';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Widget einer App')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: TextField(contextMenuBuilder: federContextMenu, 
              key: const Key('host-widget-search'),
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'App oder Widget suchen', border: OutlineInputBorder(), isDense: true),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<HostWidgetInfo>>(
              future: _all,
              builder: (context, snap) {
                if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                final shown = [for (final w in snap.data!) if (w.matches(_query)) w];
                if (shown.isEmpty) return const Center(child: Text('Keine Widgets gefunden'));
                return ListView.builder(
                  itemCount: shown.length,
                  itemBuilder: (context, i) => _WidgetRow(info: shown[i], onTap: () => Navigator.of(context).pop(shown[i])),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _WidgetRow extends StatefulWidget {
  const _WidgetRow({required this.info, required this.onTap});
  final HostWidgetInfo info;
  final VoidCallback onTap;

  @override
  State<_WidgetRow> createState() => _WidgetRowState();
}

class _WidgetRowState extends State<_WidgetRow> {
  late final Future<Uint8List?> _preview = WidgetHostApi.preview(widget.info);

  @override
  Widget build(BuildContext context) {
    return ListTile(
      key: Key('host-widget-${widget.info.package}/${widget.info.className}'),
      onTap: widget.onTap,
      leading: SizedBox(
        width: 72,
        height: 56,
        child: FutureBuilder<Uint8List?>(
          future: _preview,
          builder: (context, snap) => snap.data == null ? const Icon(Icons.widgets_outlined) : Image.memory(snap.data!, fit: BoxFit.contain, gaplessPlayback: true),
        ),
      ),
      title: Text(widget.info.label),
      subtitle: Text(widget.info.app),
    );
  }
}
