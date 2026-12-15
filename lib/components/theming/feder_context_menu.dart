import 'package:flutter_quill/flutter_quill.dart';
import 'package:material_ui/material_ui.dart';

/// Einheitliches Kontextmenü für Textauswahl in ganz Feder.
///
/// Feder zeigt immer die Ubuntu-Ansicht (Plattform „Linux"). Flutter wählt
/// dafür das Desktop-Menü: eine lange senkrechte Liste, die am markierten
/// Wort beginnt und den Rest der Markierung verdeckt. Hier wird stattdessen
/// die Mobil-Leiste verwendet: kurz, über der Markierung, weitere Einträge
/// (Übersetzen, Suche …) unter „⋮".
Widget federToolbar(
  BuildContext context,
  List<ContextMenuButtonItem> items,
  TextSelectionToolbarAnchors anchors,
) {
  return Theme(
    data: Theme.of(context).copyWith(platform: TargetPlatform.android),
    child: TextFieldTapRegion(
      child: AdaptiveTextSelectionToolbar.buttonItems(
        buttonItems: items,
        anchors: anchors,
      ),
    ),
  );
}

/// Für `TextField`, `TextFormField`, `SelectableText`.
Widget federContextMenu(BuildContext context, EditableTextState state) =>
    federToolbar(context, state.contextMenuButtonItems, state.contextMenuAnchors);

/// Für `SelectionArea`.
Widget federSelectionMenu(BuildContext context, SelectableRegionState state) =>
    federToolbar(context, state.contextMenuButtonItems, state.contextMenuAnchors);

/// Für `QuillEditor`.
Widget federQuillMenu(BuildContext context, QuillRawEditorState state) =>
    federToolbar(context, state.contextMenuButtonItems, state.contextMenuAnchors);
