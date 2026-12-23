import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/pptx/pptx_model.dart';
import 'package:saber/data/pptx/pres_rich_text.dart';

/// Bearbeitet den Text eines Objekts an seinem Platz auf der Folie.
/// [k] ist die Vergrößerung von Folienmaßen auf Bildschirmpunkte.
class PresTextField extends StatelessWidget {
  const PresTextField({super.key, required this.shape, required this.controller, required this.focus, required this.k});
  final PptxShape shape;
  final PresRichController controller;
  final FocusNode focus;
  final double k;

  @override
  Widget build(BuildContext context) {
    controller.scale = k;
    return LayoutBuilder(
      builder: (context, box) {
        final ins = shape.insets;
        return ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            final paras = controller.toParas();
            var gutter = 0.0;
            for (final p in paras) {
              final size = p.runs.first.size;
              final need = p.level * 20.0 + (p.bullet == null ? 0 : size * 1.2);
              if (need > gutter) gutter = need;
            }
            gutter *= k;
            final align = switch (paras.first.align) { 1 => TextAlign.center, 2 => TextAlign.right, 3 => TextAlign.justify, _ => TextAlign.left };
            final width = (box.maxWidth - (ins[0] + ins[2]) * k - gutter).clamp(20.0, double.infinity);
            return Align(
              alignment: shape.anchor == 'ctr' ? Alignment.centerLeft : (shape.anchor == 'b' ? Alignment.bottomLeft : Alignment.topLeft),
              child: Padding(
                padding: EdgeInsets.fromLTRB(ins[0] * k, ins[1] * k, ins[2] * k, ins[3] * k),
                child: SingleChildScrollView(
                  child: CustomPaint(
                    painter: gutter > 0 ? _Bullets(controller, paras, k, width, gutter, align) : null,
                    child: Padding(
                      padding: EdgeInsets.only(left: gutter),
                      child: SizedBox(
                        width: width,
                        child: TextField(
                          key: const Key('pres-inline-text'),
                          contextMenuBuilder: federContextMenu,
                          controller: controller,
                          focusNode: focus,
                          autofocus: true,
                          maxLines: null,
                          textAlign: align,
                          keyboardType: TextInputType.multiline,
                          textCapitalization: TextCapitalization.sentences,
                          cursorColor: Colors.blue,
                          style: controller.styleOf(controller.current),
                          strutStyle: StrutStyle.disabled,
                          decoration: const InputDecoration.collapsed(hintText: ''),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// Malt Aufzählungszeichen und Nummern neben die Zeilen des Textfelds.
class _Bullets extends CustomPainter {
  _Bullets(this.controller, this.paras, this.k, this.width, this.gutter, this.align);
  final PresRichController controller;
  final List<PptxPara> paras;
  final double k, width, gutter;
  final TextAlign align;

  @override
  void paint(Canvas canvas, Size size) {
    final text = TextPainter(
      text: TextSpan(
        children: [
          for (var i = 0; i < paras.length; i++) ...[
            for (final r in paras[i].runs) TextSpan(text: r.text, style: controller.styleOf(r)),
            if (i < paras.length - 1) TextSpan(text: '\n', style: controller.styleOf(paras[i + 1].runs.first)),
          ],
        ],
      ),
      textAlign: align,
      textDirection: TextDirection.ltr,
    )..layout(minWidth: width, maxWidth: width);
    var offset = 0;
    for (final p in paras) {
      final bullet = p.bullet;
      if (bullet != null) {
        final y = text.getOffsetForCaret(TextPosition(offset: offset), Rect.zero).dy;
        final mark = TextPainter(
          text: TextSpan(text: bullet, style: controller.styleOf(p.runs.first)),
          textDirection: TextDirection.ltr,
        )..layout();
        mark.paint(canvas, Offset(p.level * 20.0 * k, y));
        mark.dispose();
      }
      offset += p.text.length + 1;
    }
    text.dispose();
  }

  @override
  bool shouldRepaint(_Bullets old) => true;
}
