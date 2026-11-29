import 'package:flutter_quill/flutter_quill.dart';
import 'package:material_ui/material_ui.dart';

/// Formatierungsleiste für Dokumente (Haupttext sowie Kopf-/Fußzeilen).
Widget buildDocToolbar(QuillController c, {bool multiRows = false}) {
  return QuillSimpleToolbar(
    controller: c,
    config: QuillSimpleToolbarConfig(
      multiRowsDisplay: multiRows,
      showDividers: false,
      showSubscript: false,
      showSuperscript: false,
      showInlineCode: false,
      showCodeBlock: false,
      showQuote: false,
      showLink: false,
      showColorButton: true,
      showBackgroundColorButton: false,
      showSmallButton: false,
      showClipboardCut: false,
      showClipboardCopy: false,
      showClipboardPaste: false,
      showAlignmentButtons: true,
      showJustifyAlignment: true,
      showLineHeightButton: true,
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
