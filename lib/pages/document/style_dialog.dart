import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_quill/quill_delta.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/doc_export.dart';
import 'package:saber/data/doc_styles.dart';
import 'package:saber/data/documents.dart';

/// Zeichen- und Absatzmerkmale an der Stelle [end] (Zeilenende eines Absatzes).
(Map<String, dynamic>, Map<String, dynamic>) paragraphAttrs(Delta doc, int end) {
  var at = 0, lineStart = 0;
  Map<String, dynamic>? text;
  for (final op in doc.toList()) {
    final data = op.data;
    if (data is! String) {
      at += 1;
      continue;
    }
    for (var i = 0; i < data.length; i++, at++) {
      if (data[i] == '\n') {
        if (at == end) return (text ?? const {}, op.attributes ?? const {});
        lineStart = at + 1;
        text = null;
      } else if (at >= lineStart) {
        text ??= op.attributes ?? const {};
      }
    }
  }
  return (const {}, const {});
}

/// Vorlagen zuweisen, anlegen, ändern und löschen. [onChanged] nach jeder Änderung.
Future<void> showDocStylesDialog(BuildContext context, FederDoc doc, QuillController c, VoidCallback onChanged) async {
  void apply(Delta fix) {
    if (fix.isEmpty) return;
    c.document.compose(fix, ChangeSource.local);
    c.updateSelection(c.selection, ChangeSource.local);
  }

  Set<int> selected() => paragraphEnds(c.document.toDelta(), c.selection.start, c.selection.end);

  await showDialog<void>(
    useRootNavigator: false,
    context: context,
    builder: (dc) => StatefulBuilder(
      builder: (dc, set) {
        final ends = selected();
        final current = ends.isEmpty ? null : paragraphAttrs(c.document.toDelta(), ends.first).$2[docStyleAttr];

        void done() {
          onChanged();
          set(() {});
        }

        Future<void> edit(String? id) async {
          final DocStyle start;
          if (id == null) {
            final (t, b) = ends.isEmpty ? (const <String, dynamic>{}, const <String, dynamic>{}) : paragraphAttrs(c.document.toDelta(), ends.first);
            start = DocStyle.from('', t, b);
          } else {
            start = doc.styles[id]!;
          }
          final next = await showDialog<DocStyle>(useRootNavigator: false, context: dc, builder: (_) => _StyleForm(start));
          if (next == null) return;
          final key = id ?? newStyleId([...doc.styles.keys, 'Standard'], next.name);
          final old = doc.styles[key];
          doc.styles = {...doc.styles, key: next};
          final delta = c.document.toDelta();
          apply(styleChange(delta, id == null ? selected() : styledEnds(delta, key), key, next, old: old, known: doc.styles));
          done();
        }

        return AlertDialog(
          title: const Text('Formatvorlagen'),
          content: SizedBox(
            width: 380,
            child: ListView(
              shrinkWrap: true,
              children: [
                if (doc.styles.isEmpty) const Text('Noch keine Vorlagen. „Neu“ übernimmt die Formatierung des Absatzes an der Schreibmarke.'),
                for (final e in doc.styles.entries)
                  ListTile(
                    key: Key('style-${e.key}'),
                    dense: true,
                    selected: current == e.key,
                    title: Text(e.value.name),
                    onTap: () {
                      apply(styleChange(c.document.toDelta(), selected(), e.key, e.value, known: doc.styles));
                      done();
                    },
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(key: Key('style-edit-${e.key}'), tooltip: 'Ändern', icon: const Icon(Icons.edit), onPressed: () => edit(e.key)),
                        IconButton(
                          key: Key('style-del-${e.key}'),
                          tooltip: 'Vorlage löschen (Formatierung bleibt)',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () {
                            final delta = c.document.toDelta();
                            apply(styleChange(delta, styledEnds(delta, e.key), e.key, null));
                            doc.styles = {...doc.styles}..remove(e.key);
                            done();
                          },
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            if (current != null)
              TextButton(
                onPressed: () {
                  apply(styleChange(c.document.toDelta(), selected(), '', null));
                  done();
                },
                child: const Text('Zuordnung aufheben'),
              ),
            TextButton(key: const Key('style-new'), onPressed: () => edit(null), child: const Text('Neu')),
            TextButton(onPressed: () => Navigator.of(dc).pop(), child: const Text('Schließen')),
          ],
        );
      },
    ),
  );
}

class _StyleForm extends StatefulWidget {
  const _StyleForm(this.start);
  final DocStyle start;

  @override
  State<_StyleForm> createState() => _StyleFormState();
}

class _StyleFormState extends State<_StyleForm> {
  late final _name = TextEditingController(text: widget.start.name);
  late final Map<String, dynamic> _text = {...widget.start.text};
  late final Map<String, dynamic> _block = {...widget.start.block};

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Widget _flag(String key, String label) => FilterChip(
    label: Text(label),
    selected: _text[key] == true,
    onSelected: (v) => setState(() => v ? _text[key] = true : _text.remove(key)),
  );

  Widget _choice(String label, Map<String, dynamic> map, String key, Map<Object?, String> options) {
    final value = map[key];
    return DropdownButtonFormField<Object?>(
      decoration: InputDecoration(labelText: label),
      initialValue: value,
      items: [
        for (final e in {...options, if (value != null && !options.containsKey(value)) value: '$value'}.entries)
          DropdownMenuItem(value: e.key, child: Text(e.value)),
      ],
      onChanged: (v) => setState(() => v == null ? map.remove(key) : map[key] = v),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Vorlage'),
    content: SizedBox(
      width: 380,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('style-name'),
              controller: _name,
              contextMenuBuilder: federContextMenu,
              decoration: const InputDecoration(labelText: 'Name'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 6, children: [_flag('bold', 'Fett'), _flag('italic', 'Kursiv'), _flag('underline', 'Unterstrichen')]),
            _choice('Überschrift', _block, 'header', {null: 'Keine', 1: 'Ebene 1', 2: 'Ebene 2', 3: 'Ebene 3'}),
            _choice('Schrift', _text, 'font', {null: 'Standard', for (final e in DocDefaults.fonts.entries) e.key: e.value}),
            _choice('Größe', _text, 'size', {null: 'Standard', for (final s in [8, 9, 10, 12, 14, 16, 18, 20, 24, 28, 36]) '$s': '$s pt'}),
            _choice('Farbe', _text, 'color', {
              null: 'Schwarz',
              '#c00000': 'Rot',
              '#1f4e79': 'Dunkelblau',
              '#2e75b6': 'Blau',
              '#548235': 'Grün',
              '#7f7f7f': 'Grau',
            }),
            _choice('Ausrichtung', _block, 'align', {null: 'Links', 'center': 'Zentriert', 'right': 'Rechts', 'justify': 'Blocksatz'}),
            _choice('Zeilenabstand', _block, 'line-height', {null: 'Standard', 1.0: 'Einfach', 1.5: '1,5-fach', 2.0: 'Doppelt'}),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
      TextButton(
        key: const Key('style-save'),
        onPressed: _name.text.trim().isEmpty ? null : () => Navigator.of(context).pop(DocStyle(_name.text.trim(), text: _text, block: _block)),
        child: const Text('Speichern'),
      ),
    ],
  );
}
