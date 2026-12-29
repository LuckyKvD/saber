import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/open_docs.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/sheets.dart';

/// Reiter der offenen Dokumente und Tabellen; erscheint ab zwei Dateien.
/// Beim Wechsel wird der bisherige Editor ersetzt; er speichert dabei wie beim Schließen.
class OpenDocsBar extends StatefulWidget {
  const OpenDocsBar({super.key, required this.path, required this.sheet});

  final String path;
  final bool sheet;

  @override
  State<OpenDocsBar> createState() => _OpenDocsBarState();
}

class _OpenDocsBarState extends State<OpenDocsBar> {
  @override
  void initState() {
    super.initState();
    OpenDocs.add(widget.path, sheet: widget.sheet);
  }

  bool _exists(({bool sheet, String path}) f) => f.sheet ? Sheets.exists(f.path) : Documents.exists(f.path);

  void _open(({bool sheet, String path}) f) {
    // Umbenannte oder gelöschte Dateien nicht leer neu anlegen.
    if (!_exists(f)) {
      setState(() => OpenDocs.remove(f.path, sheet: f.sheet));
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Die Datei gibt es nicht mehr.')));
      return;
    }
    context.pushReplacement(f.sheet ? RoutePaths.sheetPath(f.path) : RoutePaths.docPath(f.path));
  }

  void _close(({bool sheet, String path}) f) {
    final current = f.path == widget.path && f.sheet == widget.sheet;
    final next = OpenDocs.remove(f.path, sheet: f.sheet);
    if (!current) {
      setState(() {});
    } else if (next != null) {
      _open(next);
    } else if (context.canPop()) {
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (OpenDocs.files.length < 2 || GoRouter.maybeOf(context) == null) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return Material(
      key: const Key('open-docs'),
      color: cs.surfaceContainerHigh,
      child: SizedBox(
        height: 40,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            for (final f in OpenDocs.files)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 3),
                child: InputChip(
                  avatar: Icon(f.sheet ? Icons.table_chart_outlined : Icons.description_outlined, size: 18),
                  label: Text(f.path.split('/').last),
                  selected: f.path == widget.path && f.sheet == widget.sheet,
                  showCheckmark: false,
                  onSelected: (_) {
                    if (f.path != widget.path || f.sheet != widget.sheet) _open(f);
                  },
                  onDeleted: () => _close(f),
                  deleteButtonTooltipMessage: 'Reiter schließen',
                ),
              ),
          ],
        ),
      ),
    );
  }
}
