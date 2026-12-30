import 'dart:math';

import 'package:flutter/scheduler.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:material_ui/material_ui.dart';

/// Merkmal: Das Aussehen ist die Ubuntu-Ansicht, auch wenn die Bedienung auf Android umgestellt ist.
class FederUbuntuLook extends ThemeExtension<FederUbuntuLook> {
  const FederUbuntuLook();

  @override
  FederUbuntuLook copyWith() => this;

  @override
  FederUbuntuLook lerp(FederUbuntuLook? other, double t) => this;
}

/// Ubuntu-Aussehen, unabhängig davon, für welche Plattform die Eingabefelder arbeiten.
bool federUbuntu(ThemeData theme) => theme.platform == TargetPlatform.linux || theme.extension<FederUbuntuLook>() != null;

/// Gleiches Aussehen, aber Bedienung wie Android: Anfasser an der Markierung, langes Drücken, Lupe.
ThemeData federTouchTheme(ThemeData theme) => theme.platform != TargetPlatform.linux
    ? theme
    : theme.copyWith(platform: TargetPlatform.android, extensions: [...theme.extensions.values, const FederUbuntuLook()]);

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
  return TextFieldTapRegion(child: _FederToolbarHost(items: items, above: above, below: below));
}

/// Setzt die Leiste in das Overlay, in dem sie wirklich liegt (Version 1.55.1), und hält sie unterhalb der obersten Funktionsleiste von Feder.
///
/// Wo die Funktionsleiste endet, ist nicht überall bekannt (Overlay beginnt je nach Aufbau ganz oben oder erst darunter,
/// die gemeldete Unterkante kann fehlen). Darum gilt hier dreifach: die gemeldete Unterkante, der Anfang des Overlays und
/// eine feste Untergrenze (Statusleiste plus [federHeaderReserve]). Zeigt die Messung nach dem Zeichnen, dass die Leiste trotzdem
/// zu hoch sitzt, wird sie unter die Markierung gesetzt.
class _FederToolbarHost extends StatefulWidget {
  const _FederToolbarHost({required this.items, required this.above, required this.below});

  final List<ContextMenuButtonItem> items;
  final Offset above;
  final Offset below;

  @override
  State<_FederToolbarHost> createState() => _FederToolbarHostState();
}

class _FederToolbarHostState extends State<_FederToolbarHost> {
  final _barKey = GlobalKey();
  var _forceBelow = false;
  var _floor = 0.0;

  /// Oberste erlaubte Kante der Leiste (Bildschirmkoordinaten).
  double _minTop(Offset origin) {
    final view = View.maybeOf(context);
    final inset = view == null ? 0.0 : MediaQueryData.fromView(view).padding.top;
    final reported = federHeaderBottom.value > 0 ? federHeaderBottom.value + 8 : 0.0;
    return max(max(origin.dy + 8, reported), inset + federHeaderReserve + 8);
  }

  void _verify() {
    if (!mounted || _forceBelow) return;
    final box = _barKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    if (box.localToGlobal(Offset.zero).dy < _floor - 1) setState(() => _forceBelow = true);
  }

  @override
  Widget build(BuildContext context) {
    var origin = Offset.zero;
    final overlayBox = Overlay.maybeOf(context)?.context.findRenderObject();
    if (overlayBox is RenderBox && overlayBox.hasSize) origin = overlayBox.localToGlobal(Offset.zero);
    final minTop = _minTop(origin);
    _floor = minTop;
    final fitsAbove = !_forceBelow && widget.above.dy - federToolbarHeight - 8 >= minTop;
    final padTop = max(8.0, minTop - origin.dy);
    final local = Offset(8, padTop) + origin;
    // Nie über die Untergrenze: sonst läge die Leiste außerhalb ihres Rahmens (nicht antippbar) bzw. hinter der Funktionsleiste.
    final belowAt = Offset(widget.below.dx, max(widget.below.dy, minTop));
    SchedulerBinding.instance.addPostFrameCallback((_) => _verify());
    return Padding(
      padding: EdgeInsets.fromLTRB(8, padTop, 8, 8),
      child: CustomSingleChildLayout(
        delegate: TextSelectionToolbarLayoutDelegate(anchorAbove: widget.above - local, anchorBelow: belowAt - local, fitsAbove: fitsAbove),
        child: KeyedSubtree(key: _barKey, child: FederCompactToolbar(items: widget.items)),
      ),
    );
  }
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
const double federToolbarHeight = 40;

/// Leiste wie bei Android: Ausschneiden, Kopieren, Einfügen, Alles auswählen als Wörter, alles andere hinter „⋮“.
class FederCompactToolbar extends StatelessWidget {
  const FederCompactToolbar({super.key, required this.items});
  final List<ContextMenuButtonItem> items;

  static const _main = <ContextMenuButtonType>{
    ContextMenuButtonType.cut,
    ContextMenuButtonType.copy,
    ContextMenuButtonType.paste,
    ContextMenuButtonType.selectAll,
  };

  @override
  Widget build(BuildContext context) {
    final main = [for (final i in items) if (_main.contains(i.type) && i.onPressed != null) i];
    final more = [for (final i in items) if (!_main.contains(i.type) && i.onPressed != null) i];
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
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final i in main)
              InkWell(
                onTap: i.onPressed,
                child: Container(
                  height: federToolbarHeight,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                  child: Text(label(i), style: TextStyle(fontSize: 14, color: scheme.onSurface)),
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
