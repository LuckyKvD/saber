import 'package:material_ui/material_ui.dart';
import 'package:saber/data/doc_layout.dart';
import 'package:saber/data/documents.dart';

/// Seitenansicht eines Dokuments (schreibgeschützt, zeilengenauer Umbruch).
class DocumentPagesPage extends StatefulWidget {
  const new({super.key, required this.title, required this.doc});

  final String title;
  final FederDoc doc;

  @override
  State<DocumentPagesPage> createState() => _DocumentPagesPageState();
}

class _DocumentPagesPageState extends State<DocumentPagesPage> {
  DocLayout? _layout;
  var _ms = 0;

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(const Duration(milliseconds: 50), () {
      final sw = Stopwatch()..start();
      final l = DocLayout.build(widget.doc);
      sw.stop();
      if (mounted) {
        setState(() {
          _layout = l;
          _ms = sw.elapsedMilliseconds;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = _layout;
    return Scaffold(
      appBar: AppBar(
        title: Text(l == null ? widget.title : '${widget.title} · ${l.pages.length} Seiten'),
        actions: [
          if (l != null)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(child: Text('Layout $_ms ms')),
            ),
        ],
      ),
      body: l == null
          ? const Center(child: CircularProgressIndicator())
          : DocPagesView(layout: l),
    );
  }
}
