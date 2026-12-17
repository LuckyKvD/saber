import 'package:saber/components/theming/feder_context_menu.dart';
import '../../components/wheel_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/calendar/cal_repo.dart';
import 'package:saber/pages/calendar/cal_format.dart';

/// Suche über alle Kalender (Titel, Ort, Notizen). Gibt das gewählte Vorkommen zurück.
class CalendarSearchPage extends StatefulWidget {
  const CalendarSearchPage({super.key, required this.repo});

  final CalRepo repo;

  @override
  State<CalendarSearchPage> createState() => _CalendarSearchPageState();
}

class _CalendarSearchPageState extends State<CalendarSearchPage> {
  final _c = TextEditingController();
  List<CalOccurrence> _res = const [];
  DateTime? _from;
  DateTime? _to;

  void _run() => setState(() => _res = widget.repo.search(_c.text, limit: 400, from: _from, to: _to));

  Future<void> _pick(bool start) async {
    final cur = (start ? _from : _to) ?? DateTime.now();
    final d = await wheelDate(context: context, initialDate: cur, firstDate: DateTime(2000), lastDate: DateTime(2100));
    if (d == null) return;
    _from ??= d;
    _to ??= d;
    if (start) {
      _from = d;
      if (_to!.isBefore(d)) _to = d;
    } else {
      _to = d;
      if (_from!.isAfter(d)) _from = d;
    }
    _run();
  }

  /// Schnellwahl für Zeiträume (z. B. Januar bis Februar).
  Future<void> _monthRange() async {
    final now = DateTime.now();
    final r = await showDateRangePicker(useRootNavigator: false, 
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      initialDateRange: DateTimeRange(start: _from ?? DateTime(now.year, now.month), end: _to ?? DateTime(now.year, now.month + 1, 0)),
      helpText: 'Zeitraum wählen',
    );
    if (r == null) return;
    _from = r.start;
    _to = r.end;
    _run();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: TextField(contextMenuBuilder: federContextMenu, 
          controller: _c,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(hintText: 'Termin suchen …', border: InputBorder.none),
          onChanged: (q) => _run(),
        ),
        actions: [
          if (_c.text.isNotEmpty)
            IconButton(
              tooltip: 'Leeren',
              icon: const Icon(Icons.clear),
              onPressed: () {
                _c.clear();
                _run();
              },
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
            child: Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ActionChip(
                  key: const Key('search-range'),
                  avatar: const Icon(Icons.date_range, size: 18),
                  label: Text(_from == null ? 'Zeitraum' : '${CalFormat.dayShort(_from!)} ${_from!.year} – ${CalFormat.dayShort(_to!)} ${_to!.year}'),
                  onPressed: _monthRange,
                ),
                if (_from != null) ...[
                  ActionChip(label: const Text('Von'), onPressed: () => _pick(true)),
                  ActionChip(label: const Text('Bis'), onPressed: () => _pick(false)),
                  ActionChip(
                    avatar: const Icon(Icons.close, size: 16),
                    label: const Text('Zeitraum aus'),
                    onPressed: () {
                      _from = null;
                      _to = null;
                      _run();
                    },
                  ),
                ],
              ],
            ),
          ),
          Expanded(child: _results()),
        ],
      ),
    );
  }

  Widget _results() {
    return _c.text.trim().isEmpty && _from == null
          ? const Center(child: Text('Suche in Titel, Ort und Notizen aller sichtbaren Kalender.\nMit „Zeitraum“ eingrenzen, z. B. Januar bis Februar.', textAlign: TextAlign.center))
          : _res.isEmpty
          ? const Center(child: Text('Nichts gefunden.'))
          : ListView.builder(
              itemCount: _res.length,
              itemBuilder: (context, i) {
                final o = _res[i];
                final c = CalFormat.color(context, widget.repo.colorOf(o.event));
                return ListTile(
                  leading: Icon(Icons.circle, size: 14, color: c),
                  title: Text(o.event.title.isEmpty ? '(ohne Titel)' : o.event.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${CalFormat.dayShort(o.start)} ${o.start.year} · ${CalFormat.span(o)}${widget.repo.isTaskEvent(o.event) ? ' · Aufgabe' : ''}'),
                  trailing: o.event.isSeries ? const Icon(Icons.repeat, size: 16) : null,
                  onTap: () => Navigator.of(context).pop(o),
                );
              },
            );
  }
}
