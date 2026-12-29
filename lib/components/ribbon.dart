import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// Eine beschriftete Gruppe im Menüband: bis zu zwei Zeilen Knöpfe.
class RibbonGroup {
  const RibbonGroup(this.label, this.rows);
  final String label;
  final List<List<Widget>> rows;
}

class RibbonTab {
  const RibbonTab(this.name, this.groups);
  final String name;
  final List<RibbonGroup> groups;
}

/// Ab dieser kürzeren Seite (kleines Tablet) gibt es das Menüband; schmale Geräte behalten die Leiste.
bool useRibbon(BuildContext context) => MediaQuery.sizeOf(context).shortestSide >= 480;

/// Knopf mit Beschriftung für das Menüband.
Widget ribbonAction(IconData icon, String label, VoidCallback? onPressed, {Key? key}) => TextButton.icon(
  key: key,
  onPressed: onPressed,
  style: TextButton.styleFrom(
    visualDensity: VisualDensity.compact,
    padding: const EdgeInsets.symmetric(horizontal: 8),
    alignment: Alignment.centerLeft,
  ),
  icon: Icon(icon, size: 20),
  label: Text(label),
);

/// Menüband mit Reitern. Waagerecht verschiebbar (Finger, Maus, Mausrad), als Ganzes einklappbar
/// (Pfeil rechts oder nochmal auf den aktiven Reiter) und je Gruppe (Tippen auf ihren Namen).
class Ribbon extends StatefulWidget {
  const Ribbon({super.key, required this.id, required this.tabs});

  /// Merkt sich Reiter und eingeklappte Teile je Editor, solange die App läuft.
  final String id;
  final List<RibbonTab> tabs;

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
                            height: 32,
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            color: t.name == tab.name && open ? cs.surfaceContainer : null,
                            child: Text(
                              t.name,
                              style: TextStyle(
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
              InkWell(
                key: const Key('ribbon-collapse'),
                onTap: () => setState(() => open ? _closed.add(id) : _closed.remove(id)),
                child: SizedBox(width: 44, height: 32, child: Icon(open ? Icons.expand_less : Icons.expand_more, color: cs.onPrimaryContainer)),
              ),
            ],
          ),
        ),
        if (open)
          Material(
            color: cs.surfaceContainer,
            child: SizedBox(
              height: 92,
              child: Listener(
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
              ),
            ),
          ),
      ],
    );
  }

  Widget _group(ColorScheme cs, String key, RibbonGroup g) {
    final closed = _closedGroups.contains(key);
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () => setState(() => closed ? _closedGroups.remove(key) : _closedGroups.add(key)),
          child: Container(
            width: 20,
            color: cs.surfaceContainerHighest,
            alignment: Alignment.center,
            child: RotatedBox(
              quarterTurns: 3,
              child: Text(
                closed ? '${g.label} ▸' : g.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
              ),
            ),
          ),
        ),
        if (!closed)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final row in g.rows) SizedBox(height: 44, child: Row(mainAxisSize: MainAxisSize.min, children: row)),
              ],
            ),
          ),
        VerticalDivider(width: 1, color: cs.outlineVariant),
      ],
    );
  }
}
