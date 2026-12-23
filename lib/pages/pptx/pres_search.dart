import 'package:material_ui/material_ui.dart';
import 'package:saber/data/pptx/pptx_model.dart';

/// Fundstellen in Texten, Tabellen und Notizen: Folie (ab 0) und Zeile.
List<({int slide, String line})> searchSlides(List<PptxSlide> slides, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return const [];
  return [
    for (var i = 0; i < slides.length; i++)
      for (final line in [
        for (final s in slides[i].shapes) ...[
          for (final p in s.paras) p.text,
          for (final r in s.table?.rows ?? const <PptxRow>[])
            [for (final c in r.cells) c.paras.map((p) => p.text).join(' ')].join(' · '),
        ],
        if (slides[i].notes.isNotEmpty) ...slides[i].notes.split('\n').map((l) => 'Notiz: $l'),
      ])
        if (line.toLowerCase().contains(q)) (slide: i, line: line),
  ];
}

/// Sucht und liefert die gewählte Folie.
Future<int?> askSlideSearch(BuildContext context, List<PptxSlide> slides) {
  var query = '';
  return showDialog<int>(
    useRootNavigator: false,
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, refresh) {
        final hits = searchSlides(slides, query);
        return AlertDialog(
          title: TextField(
            key: const Key('pres-search-field'),
            autofocus: true,
            decoration: const InputDecoration(hintText: 'In der Präsentation suchen'),
            onChanged: (v) => refresh(() => query = v),
          ),
          content: SizedBox(
            width: 480,
            height: 360,
            child: hits.isEmpty
                ? Text(query.trim().isEmpty ? '' : 'Nichts gefunden.')
                : ListView(
                    children: [
                      for (final h in hits)
                        ListTile(
                          leading: Text('${h.slide + 1}'),
                          title: Text(h.line, maxLines: 2, overflow: TextOverflow.ellipsis),
                          onTap: () => Navigator.pop(c, h.slide),
                        ),
                    ],
                  ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Schließen'))],
        );
      },
    ),
  );
}
