import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/text_find.dart';

/// Suchleiste für den Dokument-Editor: Treffer markieren, vor/zurück, ersetzen, alle ersetzen.
/// Sucht im Haupttext (Text in eingebetteten Tabellenzellen ist nicht dabei).
class DocFindBar extends StatefulWidget {
  const DocFindBar({super.key, required this.controller, required this.onClose, this.onEdited});

  final QuillController controller;
  final VoidCallback onClose;

  /// Wird nach dem Ersetzen aufgerufen (z. B. zum Speichern).
  final VoidCallback? onEdited;

  @override
  State<DocFindBar> createState() => _DocFindBarState();
}

class _DocFindBarState extends State<DocFindBar> {
  final _q = TextEditingController();
  final _r = TextEditingController();
  var _case = false;
  var _replace = false;
  var _cur = -1;
  List<TextSpanHit> _hits = const [];

  QuillController get c => widget.controller;

  @override
  void dispose() {
    _q.dispose();
    _r.dispose();
    super.dispose();
  }

  String get _text => c.document.toPlainText();

  void _recount({bool select = true, int? from}) {
    _hits = TextFind.find(_text, _q.text, matchCase: _case);
    if (_hits.isEmpty) {
      _cur = -1;
    } else {
      final at = from ?? (c.selection.isValid ? c.selection.start : 0);
      final i = _hits.indexWhere((h) => h.start >= at);
      _cur = i < 0 ? 0 : i;
    }
    if (select) _show();
    setState(() {});
  }

  void _show() {
    if (_cur < 0 || _cur >= _hits.length) return;
    final h = _hits[_cur];
    c.updateSelection(TextSelection(baseOffset: h.start, extentOffset: h.end), ChangeSource.local);
  }

  void _step(int d) {
    if (_hits.isEmpty) return;
    _cur = (_cur + d) % _hits.length;
    if (_cur < 0) _cur += _hits.length;
    _show();
    setState(() {});
  }

  void _replaceOne() {
    if (_cur < 0 || _cur >= _hits.length) return;
    final h = _hits[_cur];
    final to = _r.text;
    c.replaceText(h.start, h.length, to, TextSelection.collapsed(offset: h.start + to.length));
    widget.onEdited?.call();
    _recount(from: h.start + to.length);
  }

  void _replaceAll() {
    if (_hits.isEmpty) return;
    final to = _r.text;
    // Von hinten nach vorn, damit die Stellen davor gültig bleiben.
    for (final h in _hits.reversed) {
      c.replaceText(h.start, h.length, to, null);
    }
    final n = _hits.length;
    widget.onEdited?.call();
    _recount(select: false, from: 0);
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('$n Stelle(n) ersetzt.')));
  }

  @override
  Widget build(BuildContext context) {
    final info = _q.text.isEmpty ? '' : (_hits.isEmpty ? '0' : '${_cur + 1}/${_hits.length}');
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 4, 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('doc-find-field'),
                    controller: _q,
                    autofocus: true,
                    contextMenuBuilder: federContextMenu,
                    textInputAction: TextInputAction.search,
                    decoration: const InputDecoration(hintText: 'Im Dokument suchen', isDense: true, border: InputBorder.none),
                    onChanged: (_) => _recount(),
                    onSubmitted: (_) => _step(1),
                  ),
                ),
                Text(info, key: const Key('doc-find-count')),
                IconButton(key: const Key('doc-find-prev'), tooltip: 'Vorheriger Treffer', icon: const Icon(Icons.keyboard_arrow_up), onPressed: _hits.isEmpty ? null : () => _step(-1)),
                IconButton(key: const Key('doc-find-next'), tooltip: 'Nächster Treffer', icon: const Icon(Icons.keyboard_arrow_down), onPressed: _hits.isEmpty ? null : () => _step(1)),
                IconButton(
                  key: const Key('doc-find-case'),
                  tooltip: 'Groß-/Kleinschreibung beachten',
                  isSelected: _case,
                  icon: const Icon(Icons.text_fields),
                  onPressed: () {
                    _case = !_case;
                    _recount();
                  },
                ),
                IconButton(
                  key: const Key('doc-find-toggle-replace'),
                  tooltip: 'Ersetzen',
                  isSelected: _replace,
                  icon: const Icon(Icons.find_replace),
                  onPressed: () => setState(() => _replace = !_replace),
                ),
                IconButton(key: const Key('doc-find-close'), tooltip: 'Schließen', icon: const Icon(Icons.close), onPressed: widget.onClose),
              ],
            ),
            if (_replace)
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('doc-replace-field'),
                      controller: _r,
                      contextMenuBuilder: federContextMenu,
                      decoration: const InputDecoration(hintText: 'Ersetzen durch', isDense: true, border: InputBorder.none),
                    ),
                  ),
                  TextButton(key: const Key('doc-replace-one'), onPressed: _hits.isEmpty ? null : _replaceOne, child: const Text('Ersetzen')),
                  TextButton(key: const Key('doc-replace-all'), onPressed: _hits.isEmpty ? null : _replaceAll, child: const Text('Alle')),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
