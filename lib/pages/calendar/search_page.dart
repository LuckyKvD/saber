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

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _c,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(hintText: 'Termin suchen …', border: InputBorder.none),
          onChanged: (q) => setState(() => _res = widget.repo.search(q)),
        ),
        actions: [
          if (_c.text.isNotEmpty)
            IconButton(
              tooltip: 'Leeren',
              icon: const Icon(Icons.clear),
              onPressed: () => setState(() {
                _c.clear();
                _res = const [];
              }),
            ),
        ],
      ),
      body: _c.text.trim().isEmpty
          ? const Center(child: Text('Suche in Titel, Ort und Notizen aller sichtbaren Kalender.'))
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
                  subtitle: Text('${CalFormat.dayShort(o.start)} ${o.start.year} · ${CalFormat.span(o)}'),
                  trailing: o.event.isSeries ? const Icon(Icons.repeat, size: 16) : null,
                  onTap: () => Navigator.of(context).pop(o),
                );
              },
            ),
    );
  }
}
