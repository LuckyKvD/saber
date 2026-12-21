import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Feste Bearbeiten-Zeile (Ausschneiden, Kopieren, Einfügen, Alles auswählen) für ein Textfeld, bei dem die schwebende
/// Auswahl-Leiste nicht zuverlässig sichtbar ist (Suchfeld direkt unter der obersten Funktionsleiste). Sie ist Teil der
/// Seite selbst und kann deshalb nicht verdeckt werden.
class FederEditBar extends StatelessWidget implements PreferredSizeWidget {
  const FederEditBar({super.key, required this.controller, this.onChanged});

  final TextEditingController controller;

  /// Wird nach Ausschneiden und Einfügen gerufen (das Textfeld meldet Änderungen per Programm nicht selbst).
  final VoidCallback? onChanged;

  static const double height = 40;

  @override
  Size get preferredSize => const Size.fromHeight(height);

  /// Markierter Bereich; ohne gültige Auswahl ein leerer Bereich am Ende.
  static TextSelection selectionOf(TextEditingValue v) =>
      v.selection.isValid ? v.selection : TextSelection.collapsed(offset: v.text.length);

  void _replace(String insert) {
    final v = controller.value;
    final s = selectionOf(v);
    controller.value = TextEditingValue(
      text: v.text.replaceRange(s.start, s.end, insert),
      selection: TextSelection.collapsed(offset: s.start + insert.length),
    );
    onChanged?.call();
  }

  Future<void> _copy() async {
    final v = controller.value;
    final s = selectionOf(v);
    if (s.isCollapsed) return;
    await Clipboard.setData(ClipboardData(text: s.textInside(v.text)));
  }

  Future<void> _cut() async {
    if (selectionOf(controller.value).isCollapsed) return;
    await _copy();
    _replace('');
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || text.isEmpty) return;
    _replace(text.replaceAll(RegExp(r'[\r\n]+'), ' '));
  }

  void _selectAll() => controller.selection = TextSelection(baseOffset: 0, extentOffset: controller.text.length);

  @override
  Widget build(BuildContext context) {
    // Gehört zum Textfeld: ein Tipp hier nimmt ihm weder den Fokus noch die Markierung.
    return TextFieldTapRegion(
      child: SizedBox(
        height: height,
        child: ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (context, value, _) {
            final marked = !selectionOf(value).isCollapsed;
            Widget button(String key, String label, IconData icon, VoidCallback? onPressed) => Expanded(
              child: TextButton.icon(
                key: Key('edit-bar-$key'),
                onPressed: onPressed,
                icon: Icon(icon, size: 18),
                label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            );
            return Row(
              children: [
                button('cut', 'Ausschneiden', Icons.content_cut, marked ? _cut : null),
                button('copy', 'Kopieren', Icons.content_copy, marked ? _copy : null),
                button('paste', 'Einfügen', Icons.content_paste, _paste),
                button('all', 'Alles', Icons.select_all, value.text.isEmpty ? null : _selectAll),
              ],
            );
          },
        ),
      ),
    );
  }
}
