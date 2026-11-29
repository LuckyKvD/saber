import 'dart:math' as math;

import 'package:flutter_quill/flutter_quill.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/doc_images.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/pages/document/doc_image_picker.dart';
import 'package:saber/pages/document/doc_toolbar.dart';
import 'package:saber/pages/document/image_props.dart';

/// Bearbeitet Kopf- und Fußzeilen (Rich-Text, Bilder, „Erste Seite anders“).
/// Ändert das übergebene [FederDoc] direkt und gibt true zurück, wenn
/// gespeichert werden muss.
class HeaderFooterPage extends StatefulWidget {
  const HeaderFooterPage({super.key, required this.doc});

  final FederDoc doc;

  @override
  State<HeaderFooterPage> createState() => _HeaderFooterPageState();
}

class _ImageEmbed extends EmbedBuilder {
  _ImageEmbed(this.images, this.onTap);

  final Map<String, DocImage> images;
  final Future<void> Function(DocImage) onTap;

  @override
  String get key => docImageEmbed;

  @override
  Widget build(BuildContext context, EmbedContext embedContext) {
    final id = embedContext.node.value.data as String;
    final m = images[id];
    if (m == null) return const SizedBox.shrink();
    // Der Editor reicht feste Breite durch; ohne Align würde das Bild auf die
    // volle Breite gezogen (verzerrt). Seitenverhältnis bleibt erhalten.
    return LayoutBuilder(
      builder: (context, c) {
        final k = c.maxWidth.isFinite ? math.min(1.0, c.maxWidth / m.wPt) : 1.0;
        return Align(
          alignment: Alignment.centerLeft,
          child: GestureDetector(
            onTap: () => onTap(m),
            child: Transform.rotate(
              angle: m.rot * math.pi / 180,
              child: SizedBox(
                width: m.wPt * k,
                height: m.hPt * k,
                child: Image.memory(m.data, fit: BoxFit.fill),
              ),
            ),
          ),
        );
      },
    );
  }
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

  Future<void> _imageProps(DocImage m) async {
    if (await showImageProps(context, m)) {
      _changed = true;
      setState(() {});
    }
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
            buildDocToolbar(c),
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
              child: Container(
                color: Colors.white,
                child: QuillEditor.basic(
                  key: ValueKey(_sel),
                  controller: c,
                  config: QuillEditorConfig(
                    padding: const EdgeInsets.all(12),
                    placeholder: 'Text eingeben … ("Seitenzahl" fügt die aktuelle Seite ein)',
                    embedBuilders: [_ImageEmbed(doc.images, _imageProps)],
                  ),
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text(
                'Bilder: antippen für Größe, Drehung und Position. "Frei" platzierte Bilder '
                'erscheinen hier im Text, auf der Seite aber an der eingestellten Position.',
                style: TextStyle(fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
