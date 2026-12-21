import 'dart:math';

import 'package:flutter/scheduler.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:material_ui/material_ui.dart';

/// Einheitliches Kontextmenü für Textauswahl in ganz Feder (Leiste liegt im Overlay unter der Kopfzeile).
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
  // Etwas höher als üblich, damit die Leiste die Markierung und deren Anfasser frei lässt.
  final above = anchors.primaryAnchor - const Offset(0, 8);
  final below = (anchors.secondaryAnchor ?? anchors.primaryAnchor) + const Offset(0, 4);
  return TextFieldTapRegion(
    // Das Overlay, in dem die Leiste wirklich liegt, kennt nur ein Widget darin. Der Kontext des Textfelds liegt oft in einem
    // anderen Overlay (eingebetteter Navigator unter der Kopfzeile); dessen Ursprung zu nehmen verschob die Leiste um die Höhe
    // der Kopfzeile nach oben, hinter die Kopfzeile bzw. aus dem sichtbaren Bereich.
    child: Builder(
      builder: (inner) {
        var origin = Offset.zero;
        final overlayBox = Overlay.maybeOf(inner)?.context.findRenderObject();
        if (overlayBox is RenderBox && overlayBox.hasSize) origin = overlayBox.localToGlobal(Offset.zero);
        final minTop = max(origin.dy + 8, federHeaderBottom.value > 0 ? federHeaderBottom.value + 8 : 0.0);
        final fitsAbove = above.dy - federToolbarHeight - 8 >= minTop;
        final padTop = max(8.0, minTop - origin.dy);
        final local = Offset(8, padTop) + origin;
        return Padding(
          padding: EdgeInsets.fromLTRB(8, padTop, 8, 8),
          child: CustomSingleChildLayout(
            delegate: TextSelectionToolbarLayoutDelegate(anchorAbove: above - local, anchorBelow: below - local, fitsAbove: fitsAbove),
            child: FederCompactToolbar(items: items),
          ),
        );
      },
    ),
  );
}

/// Unterkante der obersten Funktionsleiste von Feder (vom Fenster der Leiste gesetzt; 0 = unbekannt). Die Textauswahl-Leiste
/// bleibt darunter, sonst verschwindet sie hinter der Funktionsleiste.
final ValueNotifier<double> federHeaderBottom = ValueNotifier<double>(0);

/// Umhüllt die oberste Funktionsleiste und trägt nach jedem Bauen ihre Unterkante (Bildschirmkoordinaten) in
/// [federHeaderBottom] ein, egal wo die Leiste eingebaut ist.
class FederHeaderReporter extends StatefulWidget {
  const FederHeaderReporter({super.key, required this.child});
  final Widget child;

  @override
  State<FederHeaderReporter> createState() => _FederHeaderReporterState();
}

class _FederHeaderReporterState extends State<FederHeaderReporter> {
  double? _mine;

  void _measure() {
    if (!mounted) return;
    final box = context.findRenderObject();
    if (box is RenderBox && box.attached && box.hasSize) {
      final bottom = box.localToGlobal(Offset(0, box.size.height)).dy;
      if (bottom != federHeaderBottom.value) federHeaderBottom.value = bottom;
      _mine = bottom;
    }
  }

  @override
  void dispose() {
    if (_mine != null && federHeaderBottom.value == _mine) federHeaderBottom.value = 0;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    SchedulerBinding.instance.addPostFrameCallback((_) => _measure());
    return widget.child;
  }
}

/// Streifen unter der Statusleiste, den die Navigationsleiste von Feder belegt.
const double federHeaderReserve = 72;

/// Höhe der kompakten Leiste (die Standardleiste ist 44 hoch).
const double federToolbarHeight = 34;

/// Kleine Leiste: Ausschneiden, Kopieren, Einfügen, Alles auswählen als Symbole, alles andere hinter „⋮“.
class FederCompactToolbar extends StatelessWidget {
  const FederCompactToolbar({super.key, required this.items});
  final List<ContextMenuButtonItem> items;

  static const _icons = <ContextMenuButtonType, IconData>{
    ContextMenuButtonType.cut: Icons.content_cut,
    ContextMenuButtonType.copy: Icons.content_copy,
    ContextMenuButtonType.paste: Icons.content_paste,
    ContextMenuButtonType.selectAll: Icons.select_all,
  };

  @override
  Widget build(BuildContext context) {
    final main = [for (final i in items) if (_icons.containsKey(i.type) && i.onPressed != null) i];
    final more = [for (final i in items) if (!_icons.containsKey(i.type) && i.onPressed != null) i];
    final scheme = Theme.of(context).colorScheme;
    String label(ContextMenuButtonItem i) => i.label ?? AdaptiveTextSelectionToolbar.getButtonLabel(context, i);
    return Material(
      key: const Key('feder-compact-toolbar'),
      elevation: 3,
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(federToolbarHeight / 2),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        height: federToolbarHeight,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final i in main)
              Tooltip(
                message: label(i),
                child: InkWell(
                  onTap: i.onPressed,
                  child: SizedBox(width: 38, height: federToolbarHeight, child: Icon(_icons[i.type], size: 17, color: scheme.onSurface)),
                ),
              ),
            if (more.isNotEmpty)
              PopupMenuButton<int>(
                key: const Key('feder-compact-toolbar-more'),
                tooltip: 'Mehr',
                padding: EdgeInsets.zero,
                iconSize: 18,
                constraints: const BoxConstraints(minWidth: 140),
                icon: Icon(Icons.more_vert, size: 18, color: scheme.onSurface),
                onSelected: (n) => more[n].onPressed?.call(),
                itemBuilder: (_) => [
                  for (var n = 0; n < more.length; n++) PopupMenuItem<int>(value: n, height: 36, child: Text(label(more[n]), style: const TextStyle(fontSize: 14))),
                ],
              ),
          ],
        ),
      ),
    );
  }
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
