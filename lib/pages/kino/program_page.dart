import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/kino/tv_rating_chip.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/kino/xmltv.dart';
import 'package:saber/data/kino/xmltv_store.dart';

/// Programmübersicht nach Sendern aus eigenen XMLTV-Dateien oder -Adressen.
class ProgramPage extends StatefulWidget {
  const ProgramPage({super.key, this.preview, this.clock});

  /// Für Tests: fertiges Programm statt Dateien.
  final TvProgram? preview;
  final DateTime Function()? clock;

  @override
  State<ProgramPage> createState() => _ProgramPageState();
}

enum _Filter { all, evening, films }

class _ProgramPageState extends State<ProgramPage> {
  XmltvStore get store => XmltvStore.instance;
  var _program = const TvProgram();
  var _loading = true;
  var _filter = _Filter.all;
  var _day = 0;
  String? _error;

  DateTime get _now => widget.clock?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    if (widget.preview != null) {
      _program = widget.preview!;
      _loading = false;
    } else {
      unawaited(_load());
    }
  }

  Future<void> _load({bool download = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    String? error;
    var program = _program;
    try {
      // Für die Wertungen: dort liegt der TMDB-Schlüssel.
      await KinoLibrary.instance.load();
    } on Object {
      // Dann ohne Wertungen.
    }
    try {
      await store.load();
      if (download || store.stale(_now)) {
        try {
          await store.refresh();
        } on XmltvException catch (e) {
          error = e.message;
        }
      }
      program = await store.program();
    } on XmltvException catch (e) {
      error = e.message;
    } on Object {
      error = 'Das Programm konnte nicht gelesen werden.';
    }
    if (mounted) {
      setState(() {
        _program = program;
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _source() async {
    final controller = TextEditingController(text: store.addresses.join('\n'));
    final choice = await showDialog<String>(
      useRootNavigator: false,
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Programmquelle'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Feder bringt keine Quelle mit. Trag Adressen von XMLTV-Dateien ein (je Zeile eine, nur https) oder wähle eine Datei. Ob du die Quelle nutzen darfst, klärst du selbst.'),
              TextField(
                key: const Key('pg-address'),
                controller: controller,
                minLines: 2,
                maxLines: 5,
                autocorrect: false,
                keyboardType: TextInputType.multiline,
                contextMenuBuilder: federContextMenu,
                decoration: const InputDecoration(hintText: 'https://…'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Abbrechen')),
          TextButton(onPressed: () => Navigator.pop(c, 'file'), child: const Text('Datei wählen')),
          FilledButton(key: const Key('pg-save'), onPressed: () => Navigator.pop(c, 'save'), child: const Text('Laden')),
        ],
      ),
    );
    final text = controller.text;
    WidgetsBinding.instance.addPostFrameCallback((_) => controller.dispose());
    if (choice == null || !mounted) return;
    if (choice == 'save') {
      store.addresses = XmltvStore.parseAddresses(text);
      if (store.addresses.isEmpty) {
        setState(() => _error = 'Keine gültige https-Adresse eingetragen.');
        return;
      }
      await store.save();
      await _load(download: true);
      return;
    }
    final file = await FilePicker.pickFile(type: FileType.any);
    final path = file?.path;
    if (path == null || !mounted) return;
    try {
      await store.importFile(File(path));
    } on Object catch (e) {
      setState(() => _error = e is XmltvException ? e.message : 'Die Datei konnte nicht übernommen werden.');
      return;
    }
    await _load();
  }

  Future<void> _channels() async {
    final selected = {..._program.chosen};
    final ids = _program.channels.keys.toList()..sort((a, b) => _program.nameOf(a).toLowerCase().compareTo(_program.nameOf(b).toLowerCase()));
    var query = '';
    final ok = await showDialog<bool>(
      useRootNavigator: false,
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) {
          final shown = [for (final id in ids) if (_program.nameOf(id).toLowerCase().contains(query)) id];
          return AlertDialog(
            title: const Text('Sender wählen'),
            content: SizedBox(
              width: 400,
              height: 420,
              child: Column(
                children: [
                  TextField(
                    decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Sender suchen'),
                    contextMenuBuilder: federContextMenu,
                    onChanged: (v) => set(() => query = v.trim().toLowerCase()),
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: shown.length,
                      itemBuilder: (c, i) => CheckboxListTile(
                        dense: true,
                        title: Text(_program.nameOf(shown[i])),
                        value: selected.contains(shown[i]),
                        onChanged: (v) => set(() => v == true ? selected.add(shown[i]) : selected.remove(shown[i])),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Übernehmen')),
            ],
          );
        },
      ),
    );
    if (ok != true || !mounted) return;
    store.chosen = selected;
    await store.save();
    await _load();
  }

  static const _days = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];

  String _dayLabel(int offset) {
    if (offset == 0) return 'Heute';
    if (offset == 1) return 'Morgen';
    final n = _now;
    final d = DateTime(n.year, n.month, n.day + offset);
    return '${_days[d.weekday - 1]} ${d.day}.${d.month}.';
  }

  /// Sendungen des gewählten Tages; ein Fernsehtag reicht von 5 Uhr bis 5 Uhr.
  List<TvShow> _shows() {
    final n = _now;
    final from = DateTime(n.year, n.month, n.day + _day, 5);
    final to = DateTime(n.year, n.month, n.day + _day + 1, 5);
    return [
      for (final s in _program.shows)
        if (s.start.isBefore(to) &&
            (_day == 0 ? s.end.isAfter(n) : !s.start.isBefore(from)) &&
            switch (_filter) {
              _Filter.all => true,
              _Filter.evening => !s.start.isBefore(DateTime(n.year, n.month, n.day + _day, 20)),
              _Filter.films => s.isFilm,
            })
          s,
    ];
  }

  static String _clock(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  void _details(TvShow s) {
    unawaited(
      showDialog<void>(
        useRootNavigator: false,
        context: context,
        builder: (c) => AlertDialog(
          title: Text(s.title),
          content: SingleChildScrollView(
            child: SelectableText(
              [
                '${_program.nameOf(s.channel)} · ${_clock(s.start)}–${_clock(s.end)}',
                if (s.subtitle.isNotEmpty) s.subtitle,
                if (s.category.isNotEmpty) s.category,
                if (s.description.isNotEmpty) '\n${s.description}',
              ].join('\n'),
              contextMenuBuilder: federContextMenu,
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Schließen'))],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final shows = _shows();
    final byChannel = <String, List<TvShow>>{};
    for (final s in shows) {
      (byChannel[s.channel] ??= []).add(s);
    }
    final order = byChannel.keys.toList()..sort((a, b) => _program.nameOf(a).toLowerCase().compareTo(_program.nameOf(b).toLowerCase()));
    final rows = <Object>[
      for (final id in order) ...[id, ...byChannel[id]!],
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Programm'),
        actions: [
          if (_program.channels.isNotEmpty) IconButton(key: const Key('pg-channels'), tooltip: 'Sender wählen', icon: const Icon(Icons.tune), onPressed: _loading ? null : _channels),
          IconButton(tooltip: 'Neu laden', icon: const Icon(Icons.refresh), onPressed: _loading ? null : () => unawaited(_load(download: true))),
          IconButton(key: const Key('pg-source'), tooltip: 'Quelle', icon: const Icon(Icons.link), onPressed: _loading ? null : () => unawaited(_source())),
        ],
      ),
      body: Column(
        children: [
          if (_loading) const LinearProgressIndicator(),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(_error!, key: const Key('pg-error'), style: TextStyle(color: cs.error)),
            ),
          if (_program.shows.isNotEmpty) ...[
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  for (var i = 0; i < XmltvStore.days; i++)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(label: Text(_dayLabel(i)), selected: _day == i, onSelected: (_) => setState(() => _day = i)),
                    ),
                ],
              ),
            ),
            Wrap(
              spacing: 6,
              children: [
                for (final (f, label) in const [(_Filter.all, 'Alles'), (_Filter.evening, 'Ab 20 Uhr'), (_Filter.films, 'Spielfilme')])
                  ChoiceChip(label: Text(label), selected: _filter == f, onSelected: (_) => setState(() => _filter = f)),
              ],
            ),
          ],
          Expanded(
            child: rows.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        _loading
                            ? 'Lädt …'
                            : _program.channels.isEmpty
                            ? 'Noch keine Programmquelle. Oben auf das Kettensymbol tippen.'
                            : 'Hier ist nichts. Anderen Tag, Filter oder Sender wählen.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ListView.builder(
                    key: ValueKey('$_day-$_filter'),
                    itemCount: rows.length,
                    itemBuilder: (context, i) {
                      final row = rows[i];
                      if (row is String) {
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(12, 14, 12, 4),
                          child: Text(_program.nameOf(row), style: Theme.of(context).textTheme.titleMedium?.copyWith(color: cs.primary)),
                        );
                      }
                      final s = row as TvShow;
                      return ListTile(
                        dense: true,
                        leading: Text(_clock(s.start)),
                        title: Text(s.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                        subtitle: s.isFilm
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (s.subtitle.isNotEmpty) Text(s.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
                                  TvRatingLine(item: s.toItem(_program.nameOf(s.channel))),
                                ],
                              )
                            : (s.subtitle.isEmpty ? null : Text(s.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis)),
                        onTap: () => _details(s),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
