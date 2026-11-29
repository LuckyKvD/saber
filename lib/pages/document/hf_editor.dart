import 'package:flutter_quill/flutter_quill.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/doc_images.dart';
import 'package:saber/data/doc_layout.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/pages/document/doc_image_picker.dart';
import 'package:saber/pages/document/doc_toolbar.dart';
import 'package:saber/pages/document/paged_editor.dart';

/// Bearbeitet Kopf- und Fußzeilen (Rich-Text, Bilder, „Erste Seite anders“).
/// Ändert das übergebene [FederDoc] direkt und gibt true zurück, wenn
/// gespeichert werden muss.
class HeaderFooterPage extends StatefulWidget {
  const HeaderFooterPage({super.key, required this.doc});

  final FederDoc doc;

  @override
  State<HeaderFooterPage> createState() => _HeaderFooterPageState();
}

class _HeaderFooterPageState extends State<HeaderFooterPage> {
  static const _names = [
    'Kopfzeile',
    'Kopfzeile Seite 1',
    'Fußzeile',
    'Fußzeile Seite 1',
  ];

  late final List<QuillController> _ctl;
  late bool _firstDiff;
  var _sel = 0;
  var _changed = false; // (nur zur Übersicht)

  FederDoc get doc => widget.doc;

  /// Seite, auf der die Zeile bearbeitet wird (Kopfzeile beginnt 1,25 cm unter dem Rand).
  late final FederDoc _mini = FederDoc(
    delta: const [],
    margins: DocMargins(
      top: DocLayout.headerDist / DocLayout.ptPerCm,
      bottom: 2.5,
      left: doc.margins.left,
      right: doc.margins.right,
    ),
    images: doc.images,
  );

  @override
  void initState() {
    super.initState();
    _firstDiff = doc.firstDiff;
    final lists = [doc.header, doc.headerFirst, doc.footer, doc.footerFirst];
    _ctl = [
      for (final d in lists)
        QuillController(
          document: d.isEmpty ? Document() : Document.fromJson(d),
          selection: const TextSelection.collapsed(offset: 0),
        ),
    ];
    for (final c in _ctl) {
      c.document.changes.listen((_) => _changed = true);
    }
  }

  @override
  void dispose() {
    for (final c in _ctl) {
      c.dispose();
    }
    super.dispose();
  }

  void _apply() {
    List<dynamic> d(int i) {
      final c = _ctl[i];
      final plain = c.document.toPlainText().trim();
      final json = c.document.toDelta().toJson();
      // nur ein leerer Absatz = keine Zeile
      return plain.isEmpty && docImageIds(json).isEmpty ? const [] : json;
    }

    doc.header = d(0);
    doc.headerFirst = d(1);
    doc.footer = d(2);
    doc.footerFirst = d(3);
    doc.firstDiff = _firstDiff;
  }

  Future<void> _insertImage() async {
    final c = _ctl[_sel];
    final img = await pickDocImage(context, maxWidthPt: 160);
    if (img == null || !mounted) return;
    final id = newDocImageId();
    doc.images[id] = img;
    ImageStore.preload(doc.images);
    final s = c.selection;
    final at = s.start.clamp(0, c.document.length - 1);
    c.replaceText(at, s.end - s.start, Embeddable(docImageEmbed, id), TextSelection.collapsed(offset: at + 1));
    _changed = true;
    setState(() {});
  }

  void _insertToken(String t) {
    final c = _ctl[_sel];
    final s = c.selection;
    final at = s.start.clamp(0, c.document.length - 1);
    c.replaceText(at, s.end - s.start, t, TextSelection.collapsed(offset: at + t.length));
  }

  /// Ausrichtung des Absatzes: links, zentriert, rechts, Blocksatz.
  Widget _alignBar(QuillController c) {
    final cur = c.getSelectionStyle().attributes[Attribute.align.key]?.value;
    Widget b(IconData icon, String tip, Attribute a, Object? value) => IconButton(
      tooltip: tip,
      isSelected: cur == value || (value == 'left' && cur == null),
      icon: Icon(icon),
      onPressed: () {
        c.formatSelection(cur == value && value != 'left' ? Attribute.clone(a, null) : a);
        setState(() {});
      },
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          const Text('Ausrichtung'),
          const SizedBox(width: 8),
          b(Icons.format_align_left, 'Linksbündig', Attribute.leftAlignment, 'left'),
          b(Icons.format_align_center, 'Zentriert', Attribute.centerAlignment, 'center'),
          b(Icons.format_align_right, 'Rechtsbündig', Attribute.rightAlignment, 'right'),
          b(Icons.format_align_justify, 'Blocksatz', Attribute.justifyAlignment, 'justify'),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visible = [0, if (_firstDiff) 1, 2, if (_firstDiff) 3];
    if (!visible.contains(_sel)) _sel = 0;
    final c = _ctl[_sel];
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _apply();
        Navigator.of(context).pop(true);
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Kopf- und Fußzeile')),
        body: Column(
          children: [
            SwitchListTile(
              title: const Text('Erste Seite anders'),
              subtitle: const Text('Eigene Kopf-/Fußzeile auf Seite 1 (z. B. Briefkopf)'),
              value: _firstDiff,
              onChanged: (v) => setState(() {
                _firstDiff = v;
                _changed = true;
              }),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final i in visible)
                    ChoiceChip(
                      label: Text(_names[i]),
                      selected: _sel == i,
                      onSelected: (_) => setState(() => _sel = i),
                    ),
                ],
              ),
            ),
            buildDocToolbar(c, multiRows: true),
            _alignBar(c),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Wrap(
                spacing: 8,
                children: [
                  TextButton.icon(
                    onPressed: _insertImage,
                    icon: const Icon(Icons.image_outlined),
                    label: const Text('Bild'),
                  ),
                  TextButton(onPressed: () => _insertToken('{Seite}'), child: const Text('Seitenzahl')),
                  TextButton(onPressed: () => _insertToken('{Seiten}'), child: const Text('Seitenanzahl')),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: PagedEditor(
                key: ValueKey(_sel),
                controller: c,
                doc: _mini,
                onDocChanged: () => _changed = true,
              ),
            ),
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text(
                'Bild antippen: Punkte ziehen Größe, oberer Kreis dreht, das Bild selbst '
                'lässt sich verschieben; die Leiste darunter stellt „Text läuft herum“ ein '
                'und entfernt den Hintergrund. Die Zeile wird so gesetzt wie der Text.',
                style: TextStyle(fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
