import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/presentations.dart';
import 'package:saber/pages/pptx/pres_editor_page.dart';
import 'package:saber/components/switch_cover.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/open_docs.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/sheets.dart';

/// Verlässt den aktuellen Editor (er speichert beim Schließen wie immer) und öffnet [target].
/// Mit [cover] bleibt währenddessen eine leere Fläche stehen, statt der Dateiübersicht.
void switchEditor(BuildContext context, Future<void> Function(BuildContext context) target, {bool cover = false}) {
  final navigator = Navigator.of(context);
  SwitchCover.switches++;
  if (GoRouter.maybeOf(context)?.canPop() ?? false) context.pop();
  if (!cover) {
    unawaited(target(navigator.context));
    return;
  }
  // Erst nach dem Schließen auflegen, sonst verschwände die Fläche mit dem alten Editor.
  WidgetsBinding.instance
    ..addPostFrameCallback((_) {
      SwitchCover.show(navigator);
      unawaited(target(navigator.context));
    })
    ..ensureVisualUpdate();
}

bool _exists(OpenDoc f) => f.pres
    ? FileManager.doesFileExist('${f.path}${Presentations.extension}')
    : (f.sheet ? Sheets.exists(f.path) : Documents.exists(f.path));

/// Wechselt auf den Reiter [f].
void openTab(BuildContext context, OpenDoc f) {
  final reopen = f.reopen;
  if (reopen != null) return switchEditor(context, reopen, cover: true);
  // Umbenannte oder gelöschte Dateien nicht leer neu anlegen.
  if (!_exists(f)) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Die Datei gibt es nicht mehr.')));
    OpenDocs.remove(f.id, sheet: f.sheet, pres: f.pres);
    return;
  }
  switchEditor(context, (c) async => unawaited(f.pres ? PresEditorPage.open(c, f.path) : c.push(f.sheet ? RoutePaths.sheetPath(f.path) : RoutePaths.docPath(f.path))));
}

/// Schließt den Reiter [f]; war er der offene, geht es beim Nachbarn weiter.
void closeTab(BuildContext context, OpenDoc f, {required bool current}) {
  final next = OpenDocs.remove(f.id, sheet: f.sheet, pres: f.pres);
  if (!current) return;
  if (next != null) {
    openTab(context, next);
  } else if (GoRouter.maybeOf(context)?.canPop() ?? false) {
    context.pop();
  }
}

/// Reiter der offenen Dokumente, Tabellen und Präsentationen.
class OpenDocsBar extends StatefulWidget {
  const OpenDocsBar({super.key, required this.path, required this.sheet, this.pres = false});

  final String path;
  final bool sheet;
  final bool pres;

  @override
  State<OpenDocsBar> createState() => _OpenDocsBarState();
}

class _OpenDocsBarState extends State<OpenDocsBar> {
  late final OpenDoc _current;

  @override
  void initState() {
    super.initState();
    _current = OpenDocs.add(widget.path, sheet: widget.sheet, pres: widget.pres);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      key: const Key('open-docs'),
      color: cs.surfaceContainerHigh,
      child: SizedBox(
        height: 30,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [for (final f in OpenDocs.files) _tab(context, cs, f)],
        ),
      ),
    );
  }

  Widget _tab(BuildContext context, ColorScheme cs, OpenDoc f) {
    final current = f.id == _current.id && f.sheet == _current.sheet && f.pres == _current.pres;
    return InkWell(
      key: Key('open-doc-${f.title}'),
      onTap: current ? null : () => setState(() => openTab(context, f)),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 200),
        padding: const EdgeInsets.only(left: 8),
        decoration: BoxDecoration(
          color: current ? cs.surface : null,
          border: Border(
            right: BorderSide(color: cs.outlineVariant),
            top: BorderSide(color: current ? cs.primary : Colors.transparent, width: 2),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(f.pres ? Icons.slideshow : (f.sheet ? Icons.table_chart_outlined : Icons.description_outlined), size: 15),
            const SizedBox(width: 6),
            Flexible(
              child: Text(f.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
            ),
            InkWell(
              key: Key('close-doc-${f.title}'),
              onTap: () => setState(() => closeTab(context, f, current: current)),
              child: const SizedBox(width: 28, height: 28, child: Icon(Icons.close, size: 14)),
            ),
          ],
        ),
      ),
    );
  }
}
