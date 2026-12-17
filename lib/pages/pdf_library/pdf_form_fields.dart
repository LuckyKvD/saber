import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/pdf_lab/pdf_append.dart';

/// Hintergrund der ausfüllbaren Felder (wie die Formular-Hervorhebung in PDF-Programmen).
const pdfFormFill = Color(0xFFE8F0FE);

/// Eingabefeld über einem Textfeld des PDFs. [scale] rechnet pt in Bildpunkte um.
class PdfFormTextInput extends StatefulWidget {
  const PdfFormTextInput({super.key, required this.field, required this.value, required this.scale, required this.onChanged});

  final PdfFormField field;
  final String value;
  final double scale;
  final ValueChanged<String> onChanged;

  @override
  State<PdfFormTextInput> createState() => _PdfFormTextInputState();
}

class _PdfFormTextInputState extends State<PdfFormTextInput> {
  late final TextEditingController _c = TextEditingController(text: widget.value);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.field;
    final pt = f.fontSize > 0 ? f.fontSize : (f.multiline ? 12.0 : 11.0);
    final style = TextStyle(fontSize: pt * widget.scale, height: 1.1, color: Colors.black);
    return ColoredBox(
      color: pdfFormFill,
      child: TextField(contextMenuBuilder: federContextMenu, 
        controller: _c,
        readOnly: f.readOnly,
        obscureText: f.password,
        maxLines: f.multiline ? null : 1,
        expands: f.multiline,
        textAlignVertical: f.multiline ? TextAlignVertical.top : TextAlignVertical.center,
        keyboardType: f.multiline ? TextInputType.multiline : TextInputType.text,
        textAlign: f.align == 1 ? TextAlign.center : (f.align == 2 ? TextAlign.right : TextAlign.left),
        inputFormatters: [if (f.maxLen > 0) LengthLimitingTextInputFormatter(f.maxLen)],
        style: style,
        cursorColor: Colors.black87,
        decoration: InputDecoration(
          isDense: true,
          border: InputBorder.none,
          contentPadding: EdgeInsets.symmetric(horizontal: 2 * widget.scale, vertical: 1 * widget.scale),
        ),
        onChanged: widget.onChanged,
      ),
    );
  }
}

/// Ankreuzfeld oder Auswahlknopf.
class PdfFormToggle extends StatelessWidget {
  const PdfFormToggle({super.key, required this.field, required this.on, required this.onTap});

  final PdfFormField field;
  final bool on;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: field.readOnly ? null : onTap,
      child: LayoutBuilder(
        builder: (c, b) {
          final s = b.biggest.shortestSide;
          return ColoredBox(
            color: pdfFormFill,
            child: Center(
              child: on
                  ? (field.kind == 'radio'
                        ? Container(width: s * 0.5, height: s * 0.5, decoration: const BoxDecoration(color: Colors.black87, shape: BoxShape.circle))
                        : Icon(Icons.check, size: s * 0.9, color: Colors.black87))
                  : null,
            ),
          );
        },
      ),
    );
  }
}

/// Auswahlfeld (Dropdown/Liste): zeigt den gewählten Text, Antippen öffnet die Auswahl.
class PdfFormChoice extends StatelessWidget {
  const PdfFormChoice({super.key, required this.field, required this.value, required this.scale, required this.onPick});

  final PdfFormField field;
  final String value;
  final double scale;
  final ValueChanged<String> onPick;

  String get _label {
    final i = field.optionValues.indexOf(value);
    return i >= 0 ? field.options[i] : value;
  }

  @override
  Widget build(BuildContext context) {
    final pt = field.fontSize > 0 ? field.fontSize : 11.0;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: field.readOnly || field.options.isEmpty
          ? null
          : () async {
              final r = await showDialog<int>(useRootNavigator: false, 
                context: context,
                builder: (c) => SimpleDialog(
                  title: Text(field.name.isEmpty ? 'Auswahl' : field.name),
                  children: [
                    for (var i = 0; i < field.options.length; i++)
                      SimpleDialogOption(
                        onPressed: () => Navigator.pop(c, i),
                        child: Text(field.options[i], style: TextStyle(fontWeight: field.optionValues[i] == value ? FontWeight.bold : FontWeight.normal)),
                      ),
                  ],
                ),
              );
              if (r != null) onPick(field.optionValues[r]);
            },
      child: ColoredBox(
        color: pdfFormFill,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 2 * scale),
          child: Row(
            children: [
              Expanded(child: Text(_label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: pt * scale, color: Colors.black))),
              Icon(Icons.arrow_drop_down, size: pt * scale * 1.4, color: Colors.black54),
            ],
          ),
        ),
      ),
    );
  }
}
