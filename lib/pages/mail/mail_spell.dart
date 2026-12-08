import 'dart:async';

import 'package:flutter/gestures.dart' show GestureRecognizer;
import 'package:flutter_quill/flutter_quill.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/spell_check.dart';
import 'package:saber/data/spell/hunspell.dart';

/// Rechtschreibprüfung (Hunspell, Deutsch) für den Mail-Editor: rote Wellenlinien unter
/// Fehlerwörtern und eine Vorschlagsleiste, sobald der Cursor in einem Fehlerwort steht.
/// Gleiche Engine und gleiches Benutzerwörterbuch wie in Dokumenten und Tabellen.
class MailSpell extends ChangeNotifier {
  MailSpell(this.controller) {
    _lastText = controller.document.toPlainText();
    controller.addListener(_onController);
    schedule();
  }

  final QuillController controller;

  bool _enabled = true;
  bool get enabled => _enabled;
  set enabled(bool v) {
    if (_enabled == v) return;
    _enabled = v;
    if (v) {
      schedule();
    } else {
      _timer?.cancel();
      _gen++;
      _issues = const [];
      _repaint();
    }
    notifyListeners();
  }

  List<SpellIssue> _issues = const [];
  List<SpellIssue> get issues => _issues;

  final _ignored = <String>{};
  Timer? _timer;
  int _gen = 0;
  var _lastText = '';
  var _disposed = false;

  void _onController() {
    final t = controller.document.toPlainText();
    if (t != _lastText) {
      _lastText = t;
      schedule();
    }
    // Auswahl geändert: Leiste und „aktuelles Wort frei lassen“ neu bewerten.
    notifyListeners();
  }

  void schedule() {
    if (!_enabled || _disposed) return;
    _timer?.cancel();
    _gen++;
    _timer = Timer(const Duration(milliseconds: 900), _run);
  }

  Future<void> _run() async {
    final gen = _gen;
    final text = controller.document.toPlainText();
    List<SpellIssue>? found;
    try {
      found = await SpellCheck.checkChunked(text, ignore: _ignored, cancelled: () => gen != _gen || _disposed);
    } catch (_) {
      return; // Wörterbuch nicht ladbar: keine Unterstreichung
    }
    if (found == null || gen != _gen || _disposed) return;
    _issues = found;
    _repaint();
    notifyListeners();
  }

  /// Der Editor baut seine Zeilen nur bei einer Änderung des Controllers neu auf;
  /// eine unveränderte Auswahl genügt dafür.
  void _repaint() {
    if (_disposed) return;
    controller.updateSelection(controller.selection, ChangeSource.local);
  }

  /// Fehlerwort, in dem der Cursor steht (bei markiertem Wort: genau dieses Wort).
  SpellIssue? get atCursor {
    final s = controller.selection;
    if (!s.isValid) return null;
    for (final i in _issues) {
      if (s.isCollapsed) {
        if (s.start >= i.start && s.start <= i.start + i.length) return i;
      } else if (s.start == i.start && s.end == i.start + i.length) {
        return i;
      }
    }
    return null;
  }

  /// Für `QuillEditorConfig.textSpanBuilder`.
  TextSpan spanBuilder(
    BuildContext? context,
    Node? node,
    int? nodeOffset,
    String? text,
    TextStyle? style,
    GestureRecognizer? recognizer,
  ) {
    // Parameter bewusst „nullable“: so passt die Funktion zu jeder Fassung von TextSpanBuilder.
    final txt = text ?? '';
    final st = style ?? const TextStyle();
    if (!_enabled || _issues.isEmpty || txt.isEmpty || node == null) {
      return TextSpan(text: txt, style: style, recognizer: recognizer);
    }
    final base = node.documentOffset + (nodeOffset ?? 0);
    final end = base + txt.length;
    final s = controller.selection;
    final caret = s.isValid && s.isCollapsed && s.start >= 0 ? s.start : -1;
    final wavy = st.copyWith(
      decoration: TextDecoration.combine([st.decoration ?? TextDecoration.none, TextDecoration.underline]),
      decorationStyle: TextDecorationStyle.wavy,
      decorationColor: Colors.red,
    );
    final parts = <TextSpan>[];
    var pos = 0;
    for (final i in _issues) {
      final a = i.start, b = i.start + i.length;
      if (b <= base || a >= end) continue;
      // Das Wort, das gerade getippt wird, bleibt frei.
      if (caret >= a && caret <= b) continue;
      final from = (a - base).clamp(0, txt.length);
      final to = (b - base).clamp(0, txt.length);
      if (from < pos) continue;
      if (from > pos) parts.add(TextSpan(text: txt.substring(pos, from), style: st, recognizer: recognizer));
      parts.add(TextSpan(text: txt.substring(from, to), style: wavy, recognizer: recognizer));
      pos = to;
    }
    if (parts.isEmpty) return TextSpan(text: txt, style: st, recognizer: recognizer);
    if (pos < txt.length) parts.add(TextSpan(text: txt.substring(pos), style: st, recognizer: recognizer));
    return TextSpan(children: parts, style: st);
  }

  Future<void> replace(SpellIssue i, String w) async {
    controller.replaceText(i.start, i.length, w, TextSelection.collapsed(offset: i.start + w.length));
  }

  Future<void> addToDictionary(SpellIssue i) async {
    await UserDictionary.add(i.word);
    schedule();
  }

  void ignore(SpellIssue i) {
    _ignored.add(i.word);
    schedule();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    controller.removeListener(_onController);
    super.dispose();
  }
}

/// Leiste mit Vorschlägen für das Fehlerwort am Cursor; leer, wenn dort alles stimmt.
class MailSpellBar extends StatelessWidget {
  const MailSpellBar({super.key, required this.spell});

  final MailSpell spell;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: spell,
      builder: (context, _) {
        final issue = spell.enabled ? spell.atCursor : null;
        if (issue == null) return const SizedBox.shrink();
        return FutureBuilder<Hunspell>(
          future: SpellCheck.engine,
          builder: (context, snap) {
            final hs = snap.data;
            final sugg = hs == null ? const <String>[] : hs.suggest(issue.word, max: 5);
            return Padding(
              key: const Key('mail-spell-bar'),
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                spacing: 6,
                runSpacing: 0,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('„${issue.word}“:', style: Theme.of(context).textTheme.labelMedium),
                  if (sugg.isEmpty) const Text('keine Vorschläge', style: TextStyle(fontSize: 12)),
                  for (final w in sugg)
                    ActionChip(
                      label: Text(w),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => spell.replace(issue, w),
                    ),
                  ActionChip(
                    avatar: const Icon(Icons.library_add_outlined, size: 16),
                    label: const Text('Wörterbuch'),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => spell.addToDictionary(issue),
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.visibility_off_outlined, size: 16),
                    label: const Text('Ignorieren'),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => spell.ignore(issue),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
