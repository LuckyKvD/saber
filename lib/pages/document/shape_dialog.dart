import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/doc_shape.dart';

/// Text, Schrift und Farben eines Textfelds oder einer Form. Liefert die
/// geänderte Kopie oder `null` bei Abbruch.
Future<DocShape?> showShapeDialog(BuildContext context, DocShape shape) => showDialog<DocShape>(
  useRootNavigator: false,
  context: context,
  builder: (_) => _ShapeDialog(shape.copy()),
);

class _ShapeDialog extends StatefulWidget {
  const _ShapeDialog(this.shape);
  final DocShape shape;

  @override
  State<_ShapeDialog> createState() => _ShapeDialogState();
}

class _ShapeDialogState extends State<_ShapeDialog> {
  late final s = widget.shape;
  late final _text = TextEditingController(text: s.text);

  static const _colors = <int>[
    0xFF000000,
    0xFF6B7280,
    0xFFFFFFFF,
    0xFFB91C1C,
    0xFF1D4ED8,
    0xFF15803D,
    0xFFFDE68A,
    0xFFDBEAFE,
    0xFFDCFCE7,
    0xFFFEE2E2,
  ];
  static const _sizes = <double>[8, 9, 10, 11, 12, 14, 16, 18, 24, 32, 48];
  static const _widths = <double>[0.5, 0.75, 1.5, 3, 4.5, 6];

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Widget _swatches(String label, int? value, ValueChanged<int?> onPick, {bool none = true}) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final c in [if (none) null, ..._colors, if (value != null && !_colors.contains(value)) value])
              InkWell(
                key: Key('shape-$label-$c'),
                onTap: () => setState(() => onPick(c)),
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: c == null ? null : Color(c),
                    shape: BoxShape.circle,
                    border: Border.all(
                      width: value == c ? 3 : 1,
                      color: value == c ? Theme.of(context).colorScheme.primary : const Color(0xFF9CA3AF),
                    ),
                  ),
                  child: c == null ? const Icon(Icons.block, size: 16) : null,
                ),
              ),
          ],
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(DocShape.kinds[s.kind] ?? 'Form'),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!s.isLine) ...[
              TextField(
                key: const Key('shape-text'),
                contextMenuBuilder: federContextMenu,
                controller: _text,
                autofocus: s.kind == 'textbox' && s.text.isEmpty,
                minLines: 2,
                maxLines: 8,
                decoration: const InputDecoration(labelText: 'Text', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  DropdownButton<double>(
                    value: s.size,
                    items: [
                      for (final v in {..._sizes, s.size}.toList()..sort())
                        DropdownMenuItem(value: v, child: Text('${v == v.roundToDouble() ? v.round() : v} pt')),
                    ],
                    onChanged: (v) => setState(() => s.size = v ?? s.size),
                  ),
                  FilterChip(label: const Text('Fett'), selected: s.bold, onSelected: (v) => setState(() => s.bold = v)),
                  FilterChip(label: const Text('Kursiv'), selected: s.italic, onSelected: (v) => setState(() => s.italic = v)),
                  for (final (value, icon, tip) in const [
                    ('left', Icons.format_align_left, 'Linksbündig'),
                    ('center', Icons.format_align_center, 'Zentriert'),
                    ('right', Icons.format_align_right, 'Rechtsbündig'),
                  ])
                    IconButton(tooltip: tip, isSelected: s.align == value, icon: Icon(icon), onPressed: () => setState(() => s.align = value)),
                ],
              ),
              _swatches('Schriftfarbe', s.color, (c) => s.color = c ?? s.color, none: false),
              _swatches('Füllung', s.fill, (c) => s.fill = c),
            ],
            _swatches('Linie', s.line, (c) => s.line = c, none: !s.isLine),
            const SizedBox(height: 8),
            DropdownButton<double>(
              value: s.lineWidth,
              items: [
                for (final v in {..._widths, s.lineWidth}.toList()..sort())
                  DropdownMenuItem(value: v, child: Text('Linienstärke ${v.toStringAsFixed(v == v.roundToDouble() ? 0 : 2)} pt')),
              ],
              onChanged: (v) => setState(() => s.lineWidth = v ?? s.lineWidth),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
      FilledButton(
        onPressed: () {
          s.text = _text.text.trimRight();
          Navigator.pop(context, s);
        },
        child: const Text('OK'),
      ),
    ],
  );
}
