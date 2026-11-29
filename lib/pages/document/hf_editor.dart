import 'dart:math' as math;

import 'package:flutter/material.dart' show AdaptiveTextSelectionToolbar, TextSelectionToolbar, TextSelectionToolbarTextButton;
import 'package:flutter/widgets.dart' show TextFieldTapRegion;
import 'package:flutter_quill/flutter_quill.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/doc_images.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/pages/document/bg_remove.dart';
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
  _ImageEmbed(this.images, this.onTap, this.onChanged);

  final Map<String, DocImage> images;
  final Future<void> Function(DocImage) onTap;
  final VoidCallback onChanged;

  @override
  String get key => docImageEmbed;

  /// Ohne das füllt das Bild die ganze Zeile: kein Text daneben, keine
  /// Ausrichtung nach rechts möglich.
  @override
  bool get expanded => false;

  @override
  Widget build(BuildContext context, EmbedContext embedContext) {
    final id = embedContext.node.value.data as String;
    final m = images[id];
    if (m == null) return const SizedBox.shrink();
    return _ResizableImage(meta: m, onTap: onTap, onChanged: onChanged);
  }
}

/// Bild im Kopf-/Fußzeilen-Editor mit Anfasser unten rechts zum Skalieren.
/// Antippen öffnet die Bild-Eigenschaften.
class _ResizableImage extends StatefulWidget {
  const _ResizableImage({required this.meta, required this.onTap, required this.onChanged});

  final DocImage meta;
  final Future<void> Function(DocImage) onTap;
  final VoidCallback onChanged;

  @override
  State<_ResizableImage> createState() => _ResizableImageState();
}

class _ResizableImageState extends State<_ResizableImage> {
  @override
  Widget build(BuildContext context) {
    final m = widget.meta;
    // Kein LayoutBuilder (Embeds brauchen Intrinsics): Breite aus dem Bildschirm
    final maxW = math.max(100.0, MediaQuery.sizeOf(context).width - 48);
    final k = math.min(1.0, maxW / m.wPt);
    final w = m.wPt * k, h = m.hPt * k;
    return SizedBox(
      width: w + 14,
      height: h + 14,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            top: 0,
            child: GestureDetector(
              onTap: () => widget.onTap(m),
              child: Transform.rotate(
                angle: m.rot * math.pi / 180,
                child: SizedBox(width: w, height: h, child: Image.memory(m.data, fit: BoxFit.fill)),
              ),
            ),
          ),
          Positioned(
            left: w - 14,
            top: h - 14,
            width: 28,
            height: 28,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanUpdate: (d) {
                final aspect = m.hPt / m.wPt;
                final nw = (m.wPt + (d.delta.dx + d.delta.dy / math.max(aspect, 0.2)) / 2 / k)
                    .clamp(16.0, 595.0)
                    .toDouble();
                setState(() {
                  m.wPt = nw;
                  m.hPt = nw * aspect;
                });
                widget.onChanged();
              },
              child: Center(
                child: Container(
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(color: const Color(0xFF2563EB), width: 2),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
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

  /// Antippen eines Bildes: Eigenschaften oder Hintergrund entfernen.
  Future<void> _imageProps(DocImage m) async {
    final a = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.tune),
              title: const Text('Größe, Drehung, Platzierung'),
              onTap: () => Navigator.pop(ctx, 'props'),
            ),
            ListTile(
              leading: const Icon(Icons.auto_fix_high),
              title: const Text('Hintergrund entfernen'),
              onTap: () => Navigator.pop(ctx, 'bg'),
            ),
          ],
        ),
      ),
    );
    if (a == null || !mounted) return;
    if (a == 'bg') {
      if (await showBackgroundRemoval(context, m)) {
        for (final e in doc.images.entries) {
          if (identical(e.value, m)) ImageStore.evict(e.key);
        }
        _changed = true;
        if (mounted) setState(() {});
      }
      return;
    }
    if (await showImageProps(context, m)) {
      _changed = true;
      setState(() {});
    }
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
              child: Container(
                color: Colors.white,
                child: QuillEditor.basic(
                  key: ValueKey(_sel),
                  controller: c,
                  config: QuillEditorConfig(
                    padding: const EdgeInsets.all(12),
                    placeholder: 'Text eingeben … ("Seitenzahl" fügt die aktuelle Seite ein)',
                    embedBuilders: [_ImageEmbed(doc.images, _imageProps, () => _changed = true)],
                    // Menü über der Markierung (nicht an der Zeigerposition über dem Text)
                    contextMenuBuilder: (ctx, state) {
                      final a = state.contextMenuAnchors;
                      final items = state.contextMenuButtonItems;
                      return TextFieldTapRegion(
                        child: TextSelectionToolbar(
                          anchorAbove: a.primaryAnchor - const Offset(0, 6),
                          anchorBelow: (a.secondaryAnchor ?? a.primaryAnchor) + const Offset(0, 6),
                          children: [
                            for (var i = 0; i < items.length; i++)
                              TextSelectionToolbarTextButton(
                                padding: TextSelectionToolbarTextButton.getPadding(i, items.length),
                                onPressed: items[i].onPressed,
                                child: Text(AdaptiveTextSelectionToolbar.getButtonLabel(ctx, items[i])),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text(
                'Bild: Punkt unten rechts zieht die Größe, Antippen öffnet Drehung und '
                'Platzierung. Mit „Ausrichtung“ schiebst du Bild und Text nach rechts oder '
                'in die Mitte. „Frei“ platzierte Bilder erscheinen hier im Text, auf der '
                'Seite aber an der eingestellten Position.',
                style: TextStyle(fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
