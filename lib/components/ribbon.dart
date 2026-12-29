import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// Eine beschriftete Gruppe im Menüband: große Knöpfe und bis zu zwei Zeilen kleine.
class RibbonGroup {
  const RibbonGroup(this.label, this.rows, {this.big = const []});
  final String label;
  final List<List<Widget>> rows;
  final List<Widget> big;
}

class RibbonTab {
  const RibbonTab(this.name, this.groups);
  final String name;
  final List<RibbonGroup> groups;
}

/// Ab dieser kürzeren Seite (kleines Tablet) gibt es das Menüband; schmale Geräte behalten die Leiste.
bool useRibbon(BuildContext context) => MediaQuery.sizeOf(context).shortestSide >= 480;

/// Von der oberen Leiste gesetzt: Ist sie abgeschaltet, braucht der Editor seine Titelzeile als Rückweg.
var topBarOff = false;

/// Mit Menüband entfällt im Editor die Titelzeile, sofern die obere Leiste als Rückweg da ist.
bool slimEditor(BuildContext context) => useRibbon(context) && !topBarOff;

const _rowHeight = 32.0;
const _bandHeight = 66.0;

Widget _bigFace(IconData icon, String label, Color color, {bool menu = false}) => Container(
  constraints: const BoxConstraints(minWidth: 52, maxWidth: 92),
  padding: const EdgeInsets.symmetric(horizontal: 6),
  child: Column(
    mainAxisAlignment: MainAxisAlignment.center,
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 22, color: color),
      Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: color)),
      if (menu) Icon(Icons.arrow_drop_down, size: 14, color: color),
    ],
  ),
);

/// Großer Knopf mit Beschriftung darunter.
Widget ribbonBig(IconData icon, String label, VoidCallback? onPressed, {Key? key}) => Builder(
  builder: (context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(key: key, onTap: onPressed, child: _bigFace(icon, label, onPressed == null ? cs.outline : cs.onSurface));
  },
);

/// Großer Knopf mit Auswahlliste.
Widget ribbonDrop(IconData icon, String label, Map<String, String> items, void Function(String value) onSelected, {Key? key}) => Builder(
  builder: (context) => PopupMenuButton<String>(
    key: key,
    tooltip: label,
    onSelected: onSelected,
    itemBuilder: (_) => [for (final e in items.entries) PopupMenuItem(value: e.key, child: Text(e.value))],
    child: _bigFace(icon, label, Theme.of(context).colorScheme.onSurface, menu: true),
  ),
);

/// Knopf mit Beschriftung für das Menüband.
Widget ribbonAction(IconData icon, String label, VoidCallback? onPressed, {Key? key}) => TextButton.icon(
  key: key,
  onPressed: onPressed,
  style: TextButton.styleFrom(
    visualDensity: VisualDensity.compact,
    padding: const EdgeInsets.symmetric(horizontal: 6),
    minimumSize: const Size(0, 28),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    textStyle: const TextStyle(fontSize: 12),
    alignment: Alignment.centerLeft,
  ),
  icon: Icon(icon, size: 16),
  label: Text(label),
);

/// Menüband mit Reitern. Waagerecht verschiebbar (Finger, Maus, Mausrad), als Ganzes einklappbar
/// (Pfeil rechts oder nochmal auf den aktiven Reiter) und je Gruppe (Tippen auf ihren Namen).
class Ribbon extends StatefulWidget {
  const Ribbon({super.key, required this.id, required this.tabs, this.quick = const []});

  /// Immer sichtbare Knöpfe rechts neben den Reitern (Rückgängig, Suchen …).
  final List<Widget> quick;

  /// Merkt sich Reiter und eingeklappte Teile je Editor, solange die App läuft.
  final String id;
  final List<RibbonTab> tabs;

  /// Für Tests: Jeder Test beginnt beim ersten Reiter, alles ausgeklappt.
  static void reset() {
    _RibbonState._tab.clear();
    _RibbonState._closed.clear();
    _RibbonState._closedGroups.clear();
  }

  @override
  State<Ribbon> createState() => _RibbonState();
}

class _RibbonState extends State<Ribbon> {
  static final _tab = <String, String>{};
  static final _closed = <String>{};
  static final _closedGroups = <String>{};
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _wheel(PointerSignalEvent e) {
    if (e is! PointerScrollEvent || !_scroll.hasClients) return;
    final d = e.scrollDelta.dx != 0 ? e.scrollDelta.dx : e.scrollDelta.dy;
    _scroll.jumpTo((_scroll.offset + d).clamp(0.0, _scroll.position.maxScrollExtent));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final id = widget.id;
    final tab = widget.tabs.firstWhere((t) => t.name == _tab[id], orElse: () => widget.tabs.first);
    final open = !_closed.contains(id);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: cs.primaryContainer,
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final t in widget.tabs)
                        InkWell(
                          key: Key('ribbon-tab-${t.name}'),
                          onTap: () => setState(() {
                            if (t.name == tab.name && open) {
                              _closed.add(id);
                            } else {
                              _closed.remove(id);
                              _tab[id] = t.name;
                            }
                          }),
                          child: Container(
                            height: 30,
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            color: t.name == tab.name && open ? cs.surfaceContainer : null,
                            child: Text(
                              t.name,
                              style: TextStyle(
                                fontSize: 13,
                                color: t.name == tab.name && open ? cs.onSurface : cs.onPrimaryContainer,
                                fontWeight: t.name == tab.name ? FontWeight.w600 : null,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (widget.quick.isNotEmpty) _compact(cs.onPrimaryContainer, Row(mainAxisSize: MainAxisSize.min, children: widget.quick)),
              InkWell(
                key: const Key('ribbon-collapse'),
                onTap: () => setState(() => open ? _closed.add(id) : _closed.remove(id)),
                child: SizedBox(width: 36, height: 30, child: Icon(open ? Icons.expand_less : Icons.expand_more, color: cs.onPrimaryContainer)),
              ),
            ],
          ),
        ),
        if (open)
          Material(
            color: cs.surfaceContainer,
            child: SizedBox(
              height: _bandHeight,
              child: _compact(cs.onSurface, Listener(
                onPointerSignal: _wheel,
                child: ScrollConfiguration(
                  behavior: ScrollConfiguration.of(context).copyWith(dragDevices: PointerDeviceKind.values.toSet()),
                  child: SingleChildScrollView(
                    key: Key('ribbon-band-${tab.name}'),
                    controller: _scroll,
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [for (final g in tab.groups) _group(cs, '$id/${tab.name}/${g.label}', g)],
                    ),
                  ),
                ),
              )),
            ),
          ),
      ],
    );
  }

  /// Schmale Knöpfe und gedeckelte Schriftvergrößerung, damit das Band niedrig bleibt.
  Widget _compact(Color color, Widget child) => Builder(
    builder: (context) => MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.1,
      child: IconButtonTheme(
        data: IconButtonThemeData(
          style: IconButton.styleFrom(
            foregroundColor: color,
            minimumSize: const Size(30, 28),
            padding: const EdgeInsets.all(2),
            iconSize: 18,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.compact,
          ),
        ),
        child: child,
      ),
    ),
  );

  Widget _group(ColorScheme cs, String key, RibbonGroup g) {
    final closed = _closedGroups.contains(key);
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () => setState(() => closed ? _closedGroups.remove(key) : _closedGroups.add(key)),
          child: Container(
            width: 18,
            color: cs.surfaceContainerHighest,
            alignment: Alignment.center,
            child: RotatedBox(
              quarterTurns: 3,
              child: Text(
                closed ? '${g.label} ▸' : g.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
              ),
            ),
          ),
        ),
        if (!closed) ...g.big,
        if (!closed && g.rows.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Höhere Bausteine werden verkleinert statt abgeschnitten.
                for (final row in g.rows)
                  SizedBox(
                    height: _rowHeight,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(mainAxisSize: MainAxisSize.min, children: row),
                    ),
                  ),
              ],
            ),
          ),
        VerticalDivider(width: 1, color: cs.outlineVariant),
      ],
    );
  }
}
