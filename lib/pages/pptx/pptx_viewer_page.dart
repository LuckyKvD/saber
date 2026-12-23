import 'package:flutter/rendering.dart' show TextDecoration;
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/pptx/pptx_model.dart';
import 'package:saber/components/page_jump.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/pages/pptx/pptx_present_page.dart';
import 'package:saber/pages/pptx/pres_pixels.dart';

/// Eine Folie, maßstabsgetreu in ihr Seitenverhältnis eingepasst.
class PptxSlideView extends StatelessWidget {
  const PptxSlideView({super.key, required this.deck, required this.slide, this.step, this.progress = 1});
  final PptxDeck deck;
  final PptxSlide slide;

  /// Wie viele animierte Objekte schon zu sehen sind; `null` = alle.
  final int? step;

  /// Stand der Animation des zuletzt hinzugekommenen Objekts (0 bis 1).
  final double progress;

  /// Die Objekte mit Animation, in der Reihenfolge ihres Erscheinens.
  static List<PptxShape> animated(PptxSlide slide) => [for (final s in slide.shapes) if (s.anim.isNotEmpty) s];

  @override
  Widget build(BuildContext context) {
    final slide = deck.effective(this.slide);
    final order = animated(this.slide);
    return AspectRatio(
      aspectRatio: deck.width / deck.height,
      child: FittedBox(
        fit: BoxFit.contain,
        child: SizedBox(
          width: deck.width,
          height: deck.height,
          child: ClipRect(
            child: Stack(
              children: [
                Positioned.fill(child: ColoredBox(color: Color(slide.background ?? 0xFFFFFFFF))),
                if (slide.backgroundImage != null)
                  Positioned.fill(child: Image.memory(slide.backgroundImage!, fit: BoxFit.fill, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
                for (final s in slide.shapes)
                  Positioned(
                    left: s.x,
                    top: s.y,
                    width: s.w < 0.5 && s.geom != 'line' ? 0.5 : s.w,
                    height: s.h < 0.5 && s.geom != 'line' ? 0.5 : s.h,
                    child: _animated(s, order.indexWhere((o) => identical(o, s)) + 1, s.rot == 0 ? _shape(s) : Transform.rotate(angle: s.rot * 3.1415926535 / 180, child: _shape(s))),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _animated(PptxShape s, int number, Widget child) {
    final shown = step;
    if (shown == null || number == 0 || number < shown) return child;
    if (number > shown) return const SizedBox.shrink();
    final p = Curves.easeOut.transform(progress.clamp(0, 1));
    if (p >= 1) return child;
    return switch (s.anim) {
      'fade' => Opacity(opacity: p, child: child),
      'fly' => Transform.translate(offset: Offset(-(s.x + s.w) * (1 - p), 0), child: child),
      'rise' => Transform.translate(offset: Offset(0, (deck.height - s.y) * (1 - p)), child: child),
      'zoom' => Transform.scale(scale: p, child: child),
      'pixel' => ClipPath(clipper: PixelClipper(progress.clamp(0, 1)), child: child),
      _ => child,
    };
  }

  Widget _shape(PptxShape s) {
    switch (s.kind) {
      case PptxKind.image:
        return Image.memory(s.image!, fit: BoxFit.fill, errorBuilder: (_, __, ___) => const SizedBox.shrink());
      case PptxKind.unsupported:
        return DecoratedBox(
          decoration: BoxDecoration(color: const Color(0x11000000), border: Border.all(color: const Color(0x55000000))),
          child: Center(
            child: Text('${s.label ?? 'Objekt'} (nicht darstellbar)', style: const TextStyle(fontSize: 14, color: Color(0xFF555555))),
          ),
        );
      case PptxKind.table:
        return _table(s.table!);
      case PptxKind.text:
      case PptxKind.shape:
        if (s.geom == 'line') {
          return CustomPaint(painter: _LinePainter(Color(s.line ?? 0xFF000000), s.lineWidth));
        }
        final deco = BoxDecoration(
          color: s.fill == null ? null : Color(s.fill!),
          border: s.line == null ? null : Border.all(color: Color(s.line!), width: s.lineWidth),
          shape: s.geom == 'ellipse' ? BoxShape.circle : BoxShape.rectangle,
          borderRadius: s.geom == 'roundRect' ? const BorderRadius.all(Radius.circular(12)) : null,
        );
        // Ellipse: BoxShape.circle würde ein Quadrat erzwingen, daher bei Ellipsen den Rand über Radius lösen.
        final decoration = s.geom == 'ellipse'
            ? BoxDecoration(
                color: deco.color,
                border: deco.border,
                borderRadius: BorderRadius.all(Radius.elliptical(s.w / 2, s.h / 2)),
              )
            : deco;
        return DecoratedBox(decoration: decoration, child: _text(s.paras, s.w, s.h, s.insets, s.anchor));
    }
  }

  Widget _table(PptxTable t) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final r in t.rows)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < r.cells.length; i++)
                if (!r.cells[i].skip)
                  _cell(r.cells[i], _span(t, i, r.cells[i].span), r.height),
            ],
          ),
      ],
    );
  }

  double _span(PptxTable t, int i, int span) {
    var w = 0.0;
    for (var k = i; k < i + span && k < t.colWidths.length; k++) {
      w += t.colWidths[k];
    }
    return w;
  }

  Widget _cell(PptxCell c, double w, double h) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.fill == null ? null : Color(c.fill!),
        border: Border.all(color: const Color(0x33000000), width: 0.5),
      ),
      child: _text(c.paras, w, h <= 0 ? 24 : h, const [5, 3, 5, 3], 't'),
    );
  }

  Widget _text(List<PptxPara> paras, double w, double h, List<double> ins, String anchor) {
    if (paras.isEmpty) return SizedBox(width: w, height: h);
    final innerW = (w - ins[0] - ins[2]).clamp(1.0, double.infinity);
    final align = anchor == 'ctr' ? Alignment.centerLeft : (anchor == 'b' ? Alignment.bottomLeft : Alignment.topLeft);
    return SizedBox(
      width: w,
      height: h,
      child: Padding(
        padding: EdgeInsets.fromLTRB(ins[0], ins[1], ins[2], ins[3]),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: align,
          child: SizedBox(
            width: innerW,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (final p in paras) _para(p)],
            ),
          ),
        ),
      ),
    );
  }

  Widget _para(PptxPara p) {
    final align = switch (p.align) { 1 => TextAlign.center, 2 => TextAlign.right, 3 => TextAlign.justify, _ => TextAlign.left };
    final rich = RichText(
      textAlign: align,
      text: TextSpan(
        children: [
          for (final r in p.runs)
            TextSpan(
              text: r.text,
              style: TextStyle(
                color: Color(r.color),
                fontFamily: r.font,
                fontSize: r.size,
                fontWeight: r.bold ? FontWeight.bold : FontWeight.normal,
                fontStyle: r.italic ? FontStyle.italic : FontStyle.normal,
                decoration: r.underline ? TextDecoration.underline : TextDecoration.none,
                height: 1.2,
              ),
            ),
        ],
      ),
    );
    final indent = p.level * 20.0;
    if (p.bullet == null) return Padding(padding: EdgeInsets.only(left: indent), child: rich);
    final size = p.runs.isEmpty ? 18.0 : p.runs.first.size;
    final color = p.runs.isEmpty ? 0xFF000000 : p.runs.first.color;
    return Padding(
      padding: EdgeInsets.only(left: indent),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: size * 1.2,
            child: Text(p.bullet!, style: TextStyle(fontSize: size, color: Color(color), height: 1.2)),
          ),
          Expanded(child: rich),
        ],
      ),
    );
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter(this.color, this.width);
  final Color color;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = width
      ..style = PaintingStyle.stroke;
    canvas.drawLine(Offset.zero, Offset(size.width, size.height), paint);
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.color != color || old.width != width;
}

/// Betrachter für eine Präsentation: wischen zum Blättern, Notizen, Übersicht.
class PptxViewerPage extends StatefulWidget {
  const PptxViewerPage({super.key, required this.deck, required this.title});
  final PptxDeck deck;
  final String title;

  static Future<void> open(BuildContext context, PptxDeck deck, String title) {
    return Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PptxViewerPage(deck: deck, title: title)));
  }

  @override
  State<PptxViewerPage> createState() => _PptxViewerPageState();
}

class _PptxViewerPageState extends State<PptxViewerPage> {
  final _ctrl = PageController();
  var _page = 0;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _go(int i) {
    final n = widget.deck.slides.length;
    if (i < 0 || i >= n) return;
    _ctrl.animateToPage(i, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
  }

  Future<void> _jump() async {
    final i = await askPageJump(context, total: widget.deck.slides.length, current: _page);
    if (i != null && mounted) _ctrl.jumpToPage(i);
  }

  void _showNotes() {
    final s = widget.deck.slides[_page];
    showModalBottomSheet<void>(useRootNavigator: false, 
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SingleChildScrollView(child: SelectableText(contextMenuBuilder: federContextMenu, s.notes.isEmpty ? 'Keine Notizen zu dieser Folie.' : s.notes, key: const Key('pptx-notes-text'))),
        ),
      ),
    );
  }

  void _showOverview() {
    showModalBottomSheet<void>(useRootNavigator: false, 
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: widget.deck.slides.length,
          itemBuilder: (_, i) {
            final t = widget.deck.slides[i].title;
            return ListTile(
              key: Key('pptx-overview-$i'),
              leading: Text('${i + 1}'),
              title: Text(t.isEmpty ? 'Folie ${i + 1}' : t, maxLines: 2, overflow: TextOverflow.ellipsis),
              selected: i == _page,
              onTap: () {
                Navigator.of(ctx).pop();
                _ctrl.jumpToPage(i);
              },
            );
          },
        ),
      ),
    );
  }

  Future<void> _present({required bool secondScreen}) async {
    final last = await Navigator.of(context).push<int>(
      MaterialPageRoute<int>(builder: (_) => PptxPresentPage(deck: widget.deck, start: _page, secondScreen: secondScreen)),
    );
    if (mounted && last != null && _ctrl.hasClients) _ctrl.jumpToPage(last);
  }

  void _showHints() {
    showDialog<void>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nicht dargestellt'),
        content: Text(widget.deck.notes.join('\n')),
        actions: [TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('OK'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final deck = widget.deck;
    final n = deck.slides.length;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (n > 0) ...[
            IconButton(key: const Key('pptx-present'), tooltip: 'Vollbild-Präsentation', icon: const Icon(Icons.slideshow), onPressed: () => _present(secondScreen: false)),
            IconButton(key: const Key('pptx-second'), tooltip: 'Auf zweiten Bildschirm', icon: const Icon(Icons.cast), onPressed: () => _present(secondScreen: true)),
          ],
          if (deck.notes.isNotEmpty)
            IconButton(key: const Key('pptx-hints'), tooltip: 'Was fehlt', icon: const Icon(Icons.info_outline), onPressed: _showHints),
          IconButton(key: const Key('pptx-overview'), tooltip: 'Übersicht', icon: const Icon(Icons.view_list), onPressed: _showOverview),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: PageView.builder(
              key: const Key('pptx-pages'),
              controller: _ctrl,
              itemCount: n,
              onPageChanged: (i) => setState(() => _page = i),
              itemBuilder: (_, i) => Padding(
                padding: const EdgeInsets.all(8),
                child: Center(child: PptxSlideView(deck: deck, slide: deck.slides[i])),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(key: const Key('pptx-prev'), tooltip: 'Vorherige Folie', icon: const Icon(Icons.chevron_left), onPressed: _page > 0 ? () => _go(_page - 1) : null),
                TextButton(onPressed: n < 2 ? null : _jump, child: Text('${_page + 1} / $n', key: const Key('pptx-page'))),
                IconButton(key: const Key('pptx-next'), tooltip: 'Nächste Folie', icon: const Icon(Icons.chevron_right), onPressed: _page < n - 1 ? () => _go(_page + 1) : null),
                const SizedBox(width: 16),
                IconButton(
                  key: const Key('pptx-notes'),
                  tooltip: 'Notizen',
                  icon: Icon(deck.slides[_page].notes.isEmpty ? Icons.speaker_notes_off_outlined : Icons.speaker_notes),
                  onPressed: _showNotes,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
