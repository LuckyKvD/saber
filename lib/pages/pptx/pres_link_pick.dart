import 'package:material_ui/material_ui.dart';
import 'package:saber/data/pptx/pres_links.dart';
import 'package:saber/data/sheet/sheet_model.dart';

/// Gewähltes Blatt, Bereich (leer = alles Belegte) und Kopfzeile.
typedef SheetArea = ({String tab, String range, bool header});

/// Zellen mit dem Finger markieren: Ziehen wählt aus, die Kopfzeilen
/// (Buchstaben und Zahlen) verschieben den Ausschnitt.
class SheetAreaPicker extends StatefulWidget {
  const SheetAreaPicker({
    super.key,
    required this.workbook,
    required this.title,
    this.maxRows = PresLinks.maxRows,
    this.maxCols = PresLinks.maxCols,
    this.headerOption = false,
  });

  final int maxRows, maxCols;
  final bool headerOption;

  final Workbook workbook;
  final String title;

  static const cellW = 96.0, cellH = 40.0, headW = 44.0, headH = 32.0;

  @override
  State<SheetAreaPicker> createState() => _SheetAreaPickerState();
}

class _SheetAreaPickerState extends State<SheetAreaPicker> {
  late int _tab = widget.workbook.active.clamp(0, widget.workbook.sheets.length - 1);
  var _scroll = Offset.zero;
  var _view = Size.zero;
  (int, int)? _from, _to;
  var _header = true;

  /// Belegte Spalten und Zeilen.
  (int, int) get _used {
    var c = 0, r = 0;
    for (final e in widget.workbook.sheets[_tab].cells.entries) {
      if (e.value.raw.isEmpty) continue;
      if (Sheet.colOf(e.key) >= c) c = Sheet.colOf(e.key) + 1;
      if (Sheet.rowOf(e.key) >= r) r = Sheet.rowOf(e.key) + 1;
    }
    return (c, r);
  }

  int get _cols => _used.$1 + 1;
  int get _rows => _used.$2 + 1;

  void _move(Offset delta) {
    final maxX = (_cols * SheetAreaPicker.cellW - _view.width).clamp(0.0, double.infinity);
    final maxY = (_rows * SheetAreaPicker.cellH - _view.height).clamp(0.0, double.infinity);
    setState(() => _scroll = Offset((_scroll.dx + delta.dx).clamp(0.0, maxX), (_scroll.dy + delta.dy).clamp(0.0, maxY)));
  }

  (int, int) _cell(Offset p) => (
    ((p.dx + _scroll.dx) / SheetAreaPicker.cellW).floor().clamp(0, _cols - 1),
    ((p.dy + _scroll.dy) / SheetAreaPicker.cellH).floor().clamp(0, _rows - 1),
  );

  void _start(Offset p) => setState(() => _from = _to = _cell(p));

  void _drag(Offset p) {
    // Am Rand läuft der Ausschnitt mit.
    var d = Offset.zero;
    if (p.dx > _view.width - 24) d += const Offset(16, 0);
    if (p.dx < 24) d += const Offset(-16, 0);
    if (p.dy > _view.height - 24) d += const Offset(0, 12);
    if (p.dy < 24) d += const Offset(0, -12);
    if (d != Offset.zero) _move(d);
    final c = _cell(p), f = _from ?? c;
    setState(() {
      _to = (
        c.$1.clamp(f.$1 - widget.maxCols + 1, f.$1 + widget.maxCols - 1),
        c.$2.clamp(f.$2 - widget.maxRows + 1, f.$2 + widget.maxRows - 1),
      );
    });
  }

  ({int c1, int r1, int c2, int r2})? get _area {
    final a = _from, b = _to;
    if (a == null || b == null) return null;
    return (c1: a.$1 < b.$1 ? a.$1 : b.$1, r1: a.$2 < b.$2 ? a.$2 : b.$2, c2: a.$1 < b.$1 ? b.$1 : a.$1, r2: a.$2 < b.$2 ? b.$2 : a.$2);
  }

  static String _letters(int c) => c < 26 ? String.fromCharCode(65 + c) : _letters(c ~/ 26 - 1) + _letters(c % 26);

  String get _range {
    final a = _area;
    return a == null ? '' : '${_letters(a.c1)}${a.r1 + 1}:${_letters(a.c2)}${a.r2 + 1}';
  }

  Widget _box(double x, double y, double w, double h, String text, {Color? color, bool bold = false, Alignment align = Alignment.centerLeft}) => Positioned(
    left: x,
    top: y,
    width: w,
    height: h,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      alignment: align,
      decoration: BoxDecoration(color: color, border: Border.all(color: Theme.of(context).dividerColor, width: 0.5)),
      child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: bold ? const TextStyle(fontWeight: FontWeight.bold) : null),
    ),
  );

  @override
  Widget build(BuildContext context) {
    const w = SheetAreaPicker.cellW, h = SheetAreaPicker.cellH, hw = SheetAreaPicker.headW, hh = SheetAreaPicker.headH;
    final scheme = Theme.of(context).colorScheme;
    final area = _area;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: Column(
        children: [
          if (widget.workbook.sheets.length > 1)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var i = 0; i < widget.workbook.sheets.length; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: ChoiceChip(
                        label: Text(widget.workbook.sheets[i].name),
                        selected: i == _tab,
                        onSelected: (_) => setState(() {
                          _tab = i;
                          _from = _to = null;
                          _scroll = Offset.zero;
                        }),
                      ),
                    ),
                ],
              ),
            ),
          const Padding(
            padding: EdgeInsets.all(8),
            child: Text('Mit dem Finger über die Zellen ziehen. Verschieben: an den Buchstaben oder Zahlen ziehen.'),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                _view = Size(box.maxWidth - hw, box.maxHeight - hh);
                final c0 = (_scroll.dx / w).floor(), r0 = (_scroll.dy / h).floor();
                final c1 = ((_scroll.dx + _view.width) / w).ceil().clamp(0, _cols);
                final r1 = ((_scroll.dy + _view.height) / h).ceil().clamp(0, _rows);
                return Stack(
                  children: [
                    Positioned(
                      left: hw,
                      top: hh,
                      right: 0,
                      bottom: 0,
                      child: GestureDetector(
                        key: const Key('pick-grid'),
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (d) => _start(d.localPosition),
                        onPanDown: (d) => _start(d.localPosition),
                        onPanUpdate: (d) => _drag(d.localPosition),
                        child: ClipRect(
                          child: Stack(
                            children: [
                              for (var r = r0; r < r1; r++)
                                for (var c = c0; c < c1; c++)
                                  _box(
                                    c * w - _scroll.dx,
                                    r * h - _scroll.dy,
                                    w,
                                    h,
                                    widget.workbook.displayAt(_tab, c, r),
                                    color: area != null && c >= area.c1 && c <= area.c2 && r >= area.r1 && r <= area.r2 ? scheme.primaryContainer : null,
                                  ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: hw,
                      top: 0,
                      right: 0,
                      height: hh,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onHorizontalDragUpdate: (d) => _move(Offset(-d.delta.dx, 0)),
                        child: ClipRect(
                          child: Stack(children: [for (var c = c0; c < c1; c++) _box(c * w - _scroll.dx, 0, w, hh, _letters(c), bold: true, align: Alignment.center)]),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      top: hh,
                      width: hw,
                      bottom: 0,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onVerticalDragUpdate: (d) => _move(Offset(0, -d.delta.dy)),
                        child: ClipRect(
                          child: Stack(children: [for (var r = r0; r < r1; r++) _box(0, r * h - _scroll.dy, hw, h, '${r + 1}', bold: true, align: Alignment.center)]),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          if (widget.headerOption)
            SwitchListTile(title: const Text('Erste Zeile als Kopfzeile'), value: _header, onChanged: (v) => setState(() => _header = v)),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      area == null ? 'Nichts markiert' : '${area.r2 - area.r1 + 1} Zeilen × ${area.c2 - area.c1 + 1} Spalten ($_range)',
                      key: const Key('pick-info'),
                    ),
                  ),
                  TextButton(onPressed: () => Navigator.pop(context, (tab: widget.workbook.sheets[_tab].name, range: '', header: _header)), child: const Text('Alles Belegte')),
                  FilledButton(
                    key: const Key('pick-ok'),
                    onPressed: area == null ? null : () => Navigator.pop(context, (tab: widget.workbook.sheets[_tab].name, range: _range, header: _header)),
                    child: const Text('Einfügen'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Absätze eines Dokuments antippen; lang drücken wählt bis dorthin.
class DocPartsPicker extends StatefulWidget {
  const DocPartsPicker({super.key, required this.paragraphs, required this.title});

  final List<String> paragraphs;
  final String title;

  @override
  State<DocPartsPicker> createState() => _DocPartsPickerState();
}

class _DocPartsPickerState extends State<DocPartsPicker> {
  final _chosen = <int>{};
  int? _last;

  void _toggle(int i) => setState(() {
    if (!_chosen.remove(i)) _chosen.add(i);
    _last = i;
  });

  void _upTo(int i) => setState(() {
    final a = _last ?? i;
    for (var k = a < i ? a : i; k <= (a < i ? i : a); k++) {
      if (widget.paragraphs[k].trim().isNotEmpty) _chosen.add(k);
    }
    _last = i;
  });

  @override
  Widget build(BuildContext context) {
    final p = widget.paragraphs;
    final shown = [for (var i = 0; i < p.length; i++) if (p[i].trim().isNotEmpty) i];
    return Scaffold(
      appBar: AppBar(title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: Column(
        children: [
          const Padding(padding: EdgeInsets.all(8), child: Text('Absätze antippen. Lang drücken wählt alles bis dorthin.')),
          Expanded(
            child: ListView(
              children: [
                for (final i in shown)
                  ListTile(
                    key: Key('pick-para-$i'),
                    selected: _chosen.contains(i),
                    selectedTileColor: Theme.of(context).colorScheme.primaryContainer,
                    leading: Icon(_chosen.contains(i) ? Icons.check_circle : Icons.circle_outlined),
                    title: Text(p[i], maxLines: 4, overflow: TextOverflow.ellipsis),
                    onTap: () => _toggle(i),
                    onLongPress: () => _upTo(i),
                  ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  Expanded(child: Text('${_chosen.length} von ${shown.length} Absätzen')),
                  TextButton(onPressed: () => Navigator.pop(context, <(int, String)>[]), child: const Text('Ganzes Dokument')),
                  FilledButton(
                    key: const Key('pick-ok'),
                    onPressed: _chosen.isEmpty ? null : () => Navigator.pop(context, [for (final i in (_chosen.toList()..sort())) (i, p[i])]),
                    child: const Text('Einfügen'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
