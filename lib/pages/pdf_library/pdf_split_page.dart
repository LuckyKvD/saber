import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/pdf_library/pdf_library.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/pages/home/home.dart';
import 'package:saber/pages/pdf_library/pdf_reader_page.dart';

/// Wählt ein PDF aus der Lesestube (mit Filterfeld). [excludeKey] fehlt in der Liste.
Future<String?> pickPdfBook(BuildContext context, {String? excludeKey}) async {
  final lib = PdfLibrary.instance;
  await lib.load();
  if (!context.mounted) return null;
  final all = lib.sorted(lib.pdfBooks.where((b) => b.key != excludeKey));
  if (all.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Es gibt kein weiteres PDF in der Lesestube.')));
    return null;
  }
  return showDialog<String>(useRootNavigator: false, 
    context: context,
    builder: (ctx) {
      var q = '';
      return StatefulBuilder(
        builder: (ctx, setS) {
          final shown = [
            for (final b in all)
              if (q.isEmpty || b.title.toLowerCase().contains(q) || b.rel.toLowerCase().contains(q)) b,
          ];
          return AlertDialog(
            title: const Text('Zweite Datei wählen'),
            content: SizedBox(
              width: 460,
              height: 420,
              child: Column(
                children: [
                  TextField(contextMenuBuilder: federContextMenu, 
                    autofocus: false,
                    decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Suchen'),
                    onChanged: (v) => setS(() => q = v.trim().toLowerCase()),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView.builder(
                      itemCount: shown.length,
                      itemBuilder: (_, i) {
                        final b = shown[i];
                        final dir = b.rel.contains('/') ? b.rel.substring(0, b.rel.lastIndexOf('/')) : b.rootName;
                        return ListTile(
                          dense: true,
                          leading: const Icon(Icons.picture_as_pdf_outlined),
                          title: Text(b.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                          subtitle: Text(dir, maxLines: 1, overflow: TextOverflow.ellipsis),
                          onTap: () => Navigator.pop(ctx, b.key),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen'))],
          );
        },
      );
    },
  );
}

/// Feder: Zwei PDFs nebeneinander. Jede Hälfte ist ein vollständiger Leser
/// (Blättern, Zoom, Anmerkungen). Der Trennstrich ist verschiebbar.
class PdfSplitPage extends StatefulWidget {
  const PdfSplitPage({super.key, required this.left, required this.right});

  final String left;
  final String? right;

  @override
  State<PdfSplitPage> createState() => _PdfSplitPageState();
}

class _PdfSplitPageState extends State<PdfSplitPage> {
  late String? _left = widget.left;
  late String? _right = widget.right;
  double _ratio = 0.5;

  void _leave() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(RoutePaths.home.replaceFirst(':subpage', HomePage.pdfSubpage));
    }
  }

  /// Schließt eine Hälfte; die andere Datei bleibt allein im Einzelleser.
  void _close(bool left) {
    final keep = left ? _right : _left;
    if (keep == null) return _leave();
    context.pushReplacement('${RoutePaths.pdfRead}?key=${Uri.encodeQueryComponent(keep)}');
  }

  Future<void> _choose(bool left) async {
    final other = left ? _right : _left;
    final k = await pickPdfBook(context, excludeKey: other);
    if (k == null || !mounted) return;
    setState(() {
      if (left) {
        _left = k;
      } else {
        _right = k;
      }
    });
  }

  Widget _pane(bool left) {
    final k = left ? _left : _right;
    if (k == null) {
      return Center(
        child: FilledButton.tonalIcon(
          icon: const Icon(Icons.add),
          label: const Text('Datei wählen'),
          onPressed: () => _choose(left),
        ),
      );
    }
    return PdfReaderPage(
      key: ValueKey('pane-$k'),
      bookKey: k,
      embedded: true,
      onClose: () => _close(left),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            const div = 16.0;
            final w = box.maxWidth - div;
            final lw = (w * _ratio).clamp(160.0, w - 160.0);
            return Row(
              children: [
                SizedBox(width: lw, child: _pane(true)),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragUpdate: (d) => setState(() => _ratio = ((lw + d.delta.dx) / w).clamp(0.2, 0.8)),
                  onDoubleTap: () => setState(() => _ratio = 0.5),
                  child: Container(
                    width: div,
                    color: cs.surfaceContainerHigh,
                    child: Center(child: Container(width: 4, height: 48, decoration: BoxDecoration(color: cs.outline, borderRadius: BorderRadius.circular(2)))),
                  ),
                ),
                Expanded(child: _pane(false)),
              ],
            );
          },
        ),
      ),
    );
  }
}
