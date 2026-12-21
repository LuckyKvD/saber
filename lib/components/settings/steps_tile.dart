import 'package:material_ui/material_ui.dart';
import 'package:saber/data/health_steps.dart';
import 'package:saber/components/theming/feder_context_menu.dart';

/// Einstellungen des Feder-Schrittewidgets: Zugriff auf Health Connect, Quellen, Modus und Ziel.
class StepsTile extends StatefulWidget {
  const StepsTile({super.key});

  @override
  State<StepsTile> createState() => _StepsTileState();
}

class _StepsTileState extends State<StepsTile> {
  StepsStatus? _status;
  bool _busy = false;
  final _goal = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _goal.dispose();
    super.dispose();
  }

  Future<void> _load([Future<StepsStatus?>? call]) async {
    setState(() => _busy = true);
    final s = await (call ?? HealthSteps.status());
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (s != null) {
        _status = s;
        _goal.text = '${s.goal}';
      }
    });
  }

  Future<void> _save({String? mode, Set<String>? sources}) {
    final s = _status;
    if (s == null) return Future.value();
    final goal = int.tryParse(_goal.text.trim()) ?? s.goal;
    return _load(HealthSteps.save(goal: goal.clamp(500, 100000), mode: mode ?? s.mode, sources: sources ?? s.selected));
  }

  String _stateText(StepsStatus s) {
    if (!s.available) {
      return 'Health Connect ist auf diesem Gerät nicht bereit. Installiere oder aktualisiere Health Connect (ab Android 14 im System).';
    }
    if (!s.granted) return 'Feder darf Schritte noch nicht lesen. Tippe auf „Zugriff erlauben“.';
    if (s.state == 'err') return 'Das Lesen hat nicht geklappt. Tippe auf „Jetzt lesen“.';
    final bg = s.background ? '' : ' Hinweis: Lesen im Hintergrund ist nicht erlaubt, das Widget aktualisiert sich dann nur, wenn du es antippst oder Feder öffnest.';
    return 'Heute: ${s.total} Schritte (Ziel ${s.goal}).$bg';
  }

  @override
  Widget build(BuildContext context) {
    final s = _status;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          key: const Key('steps-status'),
          leading: const Icon(Icons.directions_walk),
          title: const Text('Schritte-Widget'),
          subtitle: Text(
            s == null
                ? 'Lade …'
                : '${_stateText(s)}\nDas Widget „Feder Schritte“ fügst du über die Widget-Auswahl hinzu. Die Zahlen bleiben auf diesem Gerät (Health Connect liegt pro Gerät).',
          ),
        ),
        if (s != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              children: [
                if (s.available && !s.granted)
                  FilledButton(key: const Key('steps-request'), onPressed: _busy ? null : () => _load(HealthSteps.request()), child: const Text('Zugriff erlauben')),
                if (s.available && s.granted) OutlinedButton(key: const Key('steps-refresh'), onPressed: _busy ? null : _load, child: const Text('Jetzt lesen')),
                OutlinedButton(key: const Key('steps-open-hc'), onPressed: HealthSteps.openHealthConnect, child: const Text('Health Connect öffnen')),
              ],
            ),
          ),
        if (s != null && s.granted) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: TextField(contextMenuBuilder: federContextMenu, 
              key: const Key('steps-goal'),
              controller: _goal,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Schrittziel pro Tag (Länge des Balkens)', border: OutlineInputBorder()),
              onSubmitted: (_) => _save(),
              onTapOutside: (_) => _save(),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text('Zählweise bei mehreren Quellen', style: TextStyle(fontSize: 14)),
          ),
          RadioGroup<String>(
            groupValue: s.mode,
            onChanged: (v) {
              if (v != null) _save(mode: v);
            },
            child: Column(
              children: [
                for (final e in HealthSteps.modes.entries)
                  RadioListTile<String>(
                    key: Key('steps-mode-${e.key}'),
                    value: e.key,
                    title: Text(e.key == 'max' ? '${e.value} (empfohlen)' : e.value),
                    dense: true,
                  ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text('Quellen (keine Auswahl = alle gefundenen)', style: TextStyle(fontSize: 14)),
          ),
          if (s.sources.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Text('Noch keine Schritte in Health Connect gefunden (letzte 7 Tage).'),
            ),
          for (final src in s.sources)
            CheckboxListTile(
              key: Key('steps-source-${src.pkg}'),
              value: s.selected.contains(src.pkg),
              title: Text(src.label),
              subtitle: Text('heute ${src.steps} Schritte'),
              dense: true,
              onChanged: (v) {
                final next = {...s.selected};
                if (v == true) {
                  next.add(src.pkg);
                } else {
                  next.remove(src.pkg);
                }
                _save(sources: next);
              },
            ),
        ],
      ],
    );
  }
}
