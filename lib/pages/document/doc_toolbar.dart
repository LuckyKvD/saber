import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:flutter_quill/flutter_quill.dart';
import 'package:material_ui/material_ui.dart';

/// Formatierungsleiste für Dokumente (Haupttext sowie Kopf-/Fußzeilen).
/// [onPageBreak]: nur im Haupttext (nicht in Kopf-/Fußzeilen und Tabellenzellen).
Widget buildDocToolbar(
  QuillController c, {
  bool multiRows = false,
  VoidCallback? onPageBreak,
  VoidCallback? onComment,
  VoidCallback? onFootnote,
  VoidCallback? onIndexMark,
}) {
  return QuillSimpleToolbar(
    controller: c,
    config: QuillSimpleToolbarConfig(
      multiRowsDisplay: multiRows,
      showDividers: false,
      showSubscript: true,
      showSuperscript: true,
      showInlineCode: false,
      showCodeBlock: false,
      showQuote: false,
      showLink: false,
      showColorButton: true,
      showBackgroundColorButton: true,
      showSmallButton: false,
      showClipboardCut: false,
      showClipboardCopy: false,
      showClipboardPaste: false,
      showAlignmentButtons: true,
      showJustifyAlignment: true,
      showLineHeightButton: true,
      customButtons: [
        if (onPageBreak != null)
          QuillToolbarCustomButtonOptions(
            icon: const Icon(Icons.insert_page_break_outlined),
            tooltip: 'Seitenumbruch einfügen',
            onPressed: onPageBreak,
          ),
        if (onFootnote != null)
          QuillToolbarCustomButtonOptions(
            icon: const Icon(Icons.vertical_align_bottom),
            tooltip: 'Fußnote einfügen',
            onPressed: onFootnote,
          ),
        if (onComment != null)
          QuillToolbarCustomButtonOptions(
            icon: const Icon(Icons.add_comment_outlined),
            tooltip: 'Kommentar einfügen',
            onPressed: onComment,
          ),
        if (onIndexMark != null)
          QuillToolbarCustomButtonOptions(
            icon: const Icon(Icons.bookmark_add_outlined),
            tooltip: 'Stichwort markieren (für das Stichwortverzeichnis)',
            onPressed: onIndexMark,
          ),
      ],
      showIndent: true,
      showSearchButton: false,
      buttonOptions: QuillSimpleToolbarButtonOptions(
        selectLineHeightStyleDropdownButton: const QuillToolbarSelectLineHeightStyleDropdownButtonOptions(
          attributes: [
            LineHeightAttribute(lineHeight: 0.5),
            LineHeightAttribute(lineHeight: 0.8),
            LineHeightAttribute(lineHeight: 0.9),
            LineHeightAttribute.lineHeightNormal,
            LineHeightAttribute.lineHeightTight,
            LineHeightAttribute.lineHeightOneAndHalf,
            LineHeightAttribute.lineHeightDouble,
          ],
        ),
        fontFamily: const QuillToolbarFontFamilyButtonOptions(
          items: {
            'Arial': 'LiberationSans',
            'Times New Roman': 'LiberationSerif',
            'Courier New': 'LiberationMono',
            'Calibri': 'Carlito',
          },
          initialValue: 'Arial',
        ),
        fontSize: QuillToolbarFontSizeButtonOptions(
          items: {
            for (final s in [8, 9, 10, 11, 12, 14, 16, 18, 20, 24, 28, 36, 48]) '$s': '$s',
          },
          initialValue: '11',
        ),
      ),
    ),
  );
}
