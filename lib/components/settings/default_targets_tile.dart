import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/settings/settings_button.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

/// Einstellungen: Standardkalender und Standardaufgabenliste für neue Einträge.
/// Beim Anlegen lässt sich beides weiterhin ändern.
class DefaultTargetsTile extends StatelessWidget {
  const DefaultTargetsTile({super.key});

  @override
  Widget build(BuildContext context) {
    return SettingsButton(
      key: const Key('settings-default-targets'),
      title: 'Standardkalender und Standardaufgabenliste',
      subtitle: 'Hier landen neue Termine und Aufgaben, wenn du beim Anlegen nichts anderes wählst.',
      icon: Icons.event_available_outlined,
      onPressed: () => unawaited(showDialog<void>(useRootNavigator: false, context: context, builder: (_) => const _DefaultTargetsDialog())),
    );
  }
}

class _DefaultTargetsDialog extends StatefulWidget {
  const _DefaultTargetsDialog();

  @override
  State<_DefaultTargetsDialog> createState() => _DefaultTargetsDialogState();
}

class _DefaultTargetsDialogState extends State<_DefaultTargetsDialog> {
  List<DavCollection>? _cals, _lists;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final c = await NextcloudDav.fetchCollections(NcKind.event);
      final l = await NextcloudDav.fetchCollections(NcKind.task);
      if (!mounted) return;
      setState(() {
        _cals = [for (final x in c) if (!x.subscribed) x];
        _lists = l;
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Kalender und Listen lassen sich gerade nicht laden. Ist Nextcloud verbunden?');
    }
  }

  Widget _drop(Key key, String label, List<DavCollection> items, String cur, void Function(String) set) {
    final value = items.any((e) => e.url.toString() == cur) ? cur : '';
    return DropdownButtonFormField<String>(
      key: key,
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        const DropdownMenuItem(value: '', child: Text('Automatisch (erster ausgewählter)')),
        for (final e in items) DropdownMenuItem(value: e.url.toString(), child: Text(e.name, overflow: TextOverflow.ellipsis)),
      ],
      onChanged: (v) => set(v ?? ''),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Standardziele'),
      content: SizedBox(
        width: 420,
        child: _error != null
            ? Text(_error!)
            : _cals == null || _lists == null
                ? const SizedBox(height: 60, child: Center(child: CircularProgressIndicator()))
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _drop(const Key('default-calendar'), 'Standardkalender', _cals!, stows.defaultCalendar.value, (v) => stows.defaultCalendar.value = v),
                      const SizedBox(height: 16),
                      _drop(const Key('default-task-list'), 'Standardaufgabenliste', _lists!, stows.defaultTaskList.value, (v) => stows.defaultTaskList.value = v),
                    ],
                  ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Fertig'))],
    );
  }
}
