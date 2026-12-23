import 'package:saber/pages/ablage_feder_ui.dart';
import 'package:saber/data/ablage/ablage_store.dart';
import 'package:saber/data/ablage/ablage_feder.dart';
import 'package:saber/data/ablage/ablage_drop.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/components/scroll_actions.dart';
import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/calc/calc_engine.dart';
import 'package:saber/data/calc/calc_export.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/prefs.dart';

/// Feder: Tischrechner mit Papierstreifen (Grundrechenarten, Klammern,
/// Speichertasten, Druckgeräusch). Der Streifen lässt sich in eine Tabelle
/// oder ein Dokument übernehmen.
class CalcPage extends StatefulWidget {
  const CalcPage({super.key});

  @override
  State<CalcPage> createState() => _CalcPageState();
}

enum _K { key, print, total }

class _CalcPageState extends State<CalcPage> {
  static const _sound = MethodChannel('de.luckykvd.feder/sound');
  final c = CalcEngine.shared;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    final d = stows.calcDecimals.value;
    c.decimals = d < 0 ? null : d.clamp(0, 6).toInt();
    if (stows.calcSound.value) _play('calcInit');
    WidgetsBinding.instance.addPostFrameCallback((_) => _toEnd(jump: true));
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _play(String m) {
    try {
      _sound.invokeMethod<void>(m).catchError((_) {});
    } on Object {
      // Geräusch ist nur Zugabe.
    }
  }

  void _toEnd({bool jump = false}) {
    if (!_scroll.hasClients) return;
    final t = _scroll.position.maxScrollExtent;
    if (jump) {
      _scroll.jumpTo(t);
    } else {
      unawaited(_scroll.animateTo(t, duration: const Duration(milliseconds: 160), curve: Curves.easeOut));
    }
  }

  /// Führt eine Taste aus; je nach Wirkung Klick-, Druck- oder Summengeräusch.
  void _press(void Function() f, {_K kind = _K.key}) {
    final before = c.tape.length;
    try {
      setState(f);
    } on Object {
      // Unvorhergesehen: Rechner zurücksetzen statt abzustürzen.
      setState(c.clearAll);
      _snack('Unerwarteter Fehler – der Rechner wurde zurückgesetzt.');
      return;
    }
    final printed = c.tape.length > before;
    if (kind == _K.total || (printed && c.tape.last.isTotal)) {
      HapticFeedback.mediumImpact();
      if (stows.calcSound.value) _play('calcTotal');
    } else if (printed) {
      HapticFeedback.lightImpact();
      if (stows.calcSound.value) _play('calcPrint');
    } else {
      HapticFeedback.selectionClick();
      if (stows.calcSound.value) _play('calcKey');
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _toEnd());
  }

  // ------------------------------------------------------------- Streifen

  Widget _tape(ColorScheme cs) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final paper = dark ? const Color(0xFF2B2A27) : const Color(0xFFFBF8EF);
    final ink = dark ? const Color(0xFFE6E1D5) : const Color(0xFF2A2A2A);
    final mono = TextStyle(fontFamily: 'monospace', fontSize: 17, color: ink, height: 1.35);
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 8, 10, 4),
      decoration: BoxDecoration(
        color: paper,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
        border: Border.all(color: cs.outlineVariant),
        boxShadow: const [BoxShadow(blurRadius: 4, offset: Offset(0, 1), color: Color(0x22000000))],
      ),
      child: c.tape.isEmpty
          ? Center(child: Text('Papierstreifen\n(leer)', textAlign: TextAlign.center, style: mono.copyWith(color: ink.withValues(alpha: 0.35), fontSize: 14)))
          : ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 14),
              itemCount: c.tape.length,
              itemBuilder: (context, i) {
                final l = c.tape[i];
                if (l.op == 'C') {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text('· · · · · · C · · · · · ·', textAlign: TextAlign.center, style: mono.copyWith(fontSize: 12, color: ink.withValues(alpha: 0.4))),
                  );
                }
                final op = l.isError ? 'Fehler' : l.op;
                final text = l.isError ? '' : c.lineText(l);
                final style = l.isTotal ? mono.copyWith(fontWeight: FontWeight.bold, fontSize: 19) : mono;
                final row = Row(
                  children: [
                    Expanded(child: Text(text, textAlign: TextAlign.right, style: style)),
                    SizedBox(width: l.isError ? 70 : 34, child: Text(' $op', style: l.isError ? style.copyWith(color: cs.error) : style)),
                  ],
                );
                if (!l.isTotal) return row;
                return Padding(
                  padding: const EdgeInsets.only(top: 2, bottom: 10),
                  child: DecoratedBox(
                    decoration: BoxDecoration(border: Border(top: BorderSide(color: ink.withValues(alpha: 0.6)))),
                    child: row,
                  ),
                );
              },
            ),
    );
  }

  // ---------------------------------------------------------------- Anzeige

  Widget _display(ColorScheme cs) {
    final expr = c.expression;
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 4, 10, 4),
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(10)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              if (c.hasMemory) Text('M', style: TextStyle(color: cs.primary, fontWeight: FontWeight.bold)),
              if (c.depth > 0) Padding(padding: const EdgeInsets.only(left: 8), child: Text('( × ${c.depth}', style: TextStyle(color: cs.tertiary))),
              Expanded(
                child: Text(expr, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.right, style: TextStyle(color: cs.onSurfaceVariant, fontSize: 14)),
              ),
            ],
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(c.display, maxLines: 1, style: TextStyle(fontSize: 38, fontWeight: FontWeight.w500, color: c.error ? cs.error : cs.onSurface, fontFeatures: const [FontFeature.tabularFigures()])),
          ),
        ],
      ),
    );
  }

  // ----------------------------------------------------------------- Tasten

  Widget _key(String label, VoidCallback f, {Color? bg, Color? fg, _K kind = _K.key, VoidCallback? onLong, int flex = 1, String? tip}) {
    final cs = Theme.of(context).colorScheme;
    final b = Padding(
      padding: const EdgeInsets.all(3),
      child: SizedBox.expand(
        child: Tooltip(
          message: tip ?? '',
          child: GestureDetector(
            onLongPress: onLong == null ? null : () => _press(onLong),
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: bg ?? cs.surfaceContainerHighest,
                foregroundColor: fg ?? cs.onSurface,
                padding: EdgeInsets.zero,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () => _press(f, kind: kind),
              child: FittedBox(child: Text(label, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w500))),
            ),
          ),
        ),
      ),
    );
    return Expanded(flex: flex, child: b);
  }

  Widget _keys(ColorScheme cs) {
    Widget row(List<Widget> k) => Expanded(child: Row(children: k));
    Widget d(int n) => _key('$n', () => c.digit(n));
    final opBg = cs.secondaryContainer, opFg = cs.onSecondaryContainer;
    final mBg = cs.tertiaryContainer, mFg = cs.onTertiaryContainer;
    return Padding(
      padding: const EdgeInsets.fromLTRB(7, 2, 7, 8),
      child: Column(
        children: [
          row([
            _key('MC', c.mClear, bg: mBg, fg: mFg, tip: 'Speicher löschen'),
            _key('MR', c.mRecall, bg: mBg, fg: mFg, tip: 'Speicher abrufen'),
            _key('M−', c.mMinus, bg: mBg, fg: mFg, tip: 'Vom Speicher abziehen'),
            _key('M+', c.mPlus, bg: mBg, fg: mFg, tip: 'Zum Speicher addieren'),
          ]),
          row([
            _key('C', c.clearAll, bg: cs.errorContainer, fg: cs.onErrorContainer, onLong: c.clearEntry, tip: 'Alles löschen (lang: nur Eingabe)'),
            _key('(', c.lparen, bg: opBg, fg: opFg),
            _key(')', c.rparen, bg: opBg, fg: opFg),
            _key('⌫', c.backspace, tip: 'Letzte Ziffer löschen'),
          ]),
          row([d(7), d(8), d(9), _key('÷', () => c.op('/'), bg: opBg, fg: opFg)]),
          row([d(4), d(5), d(6), _key('×', () => c.op('*'), bg: opBg, fg: opFg)]),
          row([d(1), d(2), d(3), _key('−', () => c.op('-'), bg: opBg, fg: opFg)]),
          row([
            _key('±', c.negate),
            d(0),
            _key(',', c.dot),
            _key('+', () => c.op('+'), bg: opBg, fg: opFg),
          ]),
          row([
            _key('%', c.percent, bg: opBg, fg: opFg),
            _key('=', c.equals, bg: cs.primary, fg: cs.onPrimary, kind: _K.total, flex: 3),
          ]),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ Menü

  void _snack(String t, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(persist: false, content: Text(t), action: action));
  }

  Future<String?> _askName(String title, String initial) {
    final ctl = TextEditingController(text: initial);
    return showDialog<String>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(contextMenuBuilder: federContextMenu, controller: ctl, autofocus: true, decoration: const InputDecoration(labelText: 'Name')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctl.text.trim()), child: const Text('OK')),
        ],
      ),
    );
  }

  Future<AblageDoc?> _pick(FederKind kind) async {
    final docs = await AblageDrop.list(kind, folder: AblageFolders.tapes);
    if (!mounted) return null;
    if (docs.isEmpty) {
      _snack(kind == FederKind.sheet ? 'Im Ordner „Tippstreifen“ liegt noch keine Tabelle.' : 'Im Ordner „Tippstreifen“ liegt noch kein Dokument.');
      return null;
    }
    return showDialog<AblageDoc>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(kind == FederKind.sheet ? 'Tabelle wählen' : 'Dokument wählen'),
        children: [
          for (final d in docs) SimpleDialogOption(onPressed: () => Navigator.pop(ctx, d), child: Text(AblageDrop.label(d))),
        ],
      ),
    );
  }

  Future<void> _share() async {
    if (c.tape.isEmpty) {
      _snack('Der Streifen ist noch leer.');
      return;
    }
    final choice = await showModalBottomSheet<String>(useRootNavigator: false, 
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(title: Text('Streifen übernehmen in …'), subtitle: Text('Liegt in der Ablage, Ordner „Tippstreifen“')),
            ListTile(leading: const Icon(Icons.table_chart_outlined), title: const Text('Neue Tabelle'), onTap: () => Navigator.pop(ctx, 'ns')),
            ListTile(leading: const Icon(Icons.grid_on), title: const Text('Vorhandene Tabelle'), subtitle: const Text('Kommt in ein eigenes neues Blatt „Tippstreifen“'), onTap: () => Navigator.pop(ctx, 'es')),
            ListTile(leading: const Icon(Icons.note_add_outlined), title: const Text('Neues Dokument'), onTap: () => Navigator.pop(ctx, 'nd')),
            ListTile(leading: const Icon(Icons.description_outlined), title: const Text('Vorhandenes Dokument'), subtitle: const Text('Wird am Ende angehängt'), onTap: () => Navigator.pop(ctx, 'ed')),
            ListTile(leading: const Icon(Icons.copy), title: const Text('Als Text kopieren'), onTap: () => Navigator.pop(ctx, 'copy')),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    try {
      switch (choice) {
        case 'copy':
          await Clipboard.setData(ClipboardData(text: tapeAsText(c)));
          _snack('Streifen kopiert.');
        case 'ns':
        case 'nd':
          final kind = choice == 'ns' ? FederKind.sheet : FederKind.doc;
          final name = await _askName(kind == FederKind.sheet ? 'Name der Tabelle' : 'Name des Dokuments', 'Tippstreifen');
          if (name == null || name.isEmpty || !mounted) return;
          if (FileManager.validateFilename(name) != null) {
            _snack('Der Name enthält ungültige Zeichen.');
            return;
          }
          _opened(await AblageDrop.add(kind, AblageFolders.tapes, name, kind == FederKind.sheet ? tapeSheetContent(c) : tapeDocContent(c)));
        case 'es':
        case 'ed':
          final kind = choice == 'es' ? FederKind.sheet : FederKind.doc;
          final doc = await _pick(kind);
          if (doc == null || !mounted) return;
          _opened(await AblageDrop.update(doc.id, (old) => kind == FederKind.sheet ? tapeSheetContent(c, old) : tapeDocContent(c, old)));
      }
    } catch (e) {
      _snack('Übernahme fehlgeschlagen: $e');
    }
  }

  void _opened(AblageDoc d) {
    if (!mounted) return;
    announceAblageFile(ScaffoldMessenger.of(context), Navigator.of(context), d);
  }

  Future<void> _clearTape() async {
    if (c.tape.isEmpty) return;
    final ok = await showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Streifen leeren?'),
        content: const Text('Der Papierstreifen wird gelöscht. Das lässt sich nicht rückgängig machen.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Leeren')),
        ],
      ),
    );
    if (ok == true && mounted) setState(c.clearTape);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Tischrechner'),
        actions: [ScrollActions(children: [
          IconButton(
            tooltip: stows.calcSound.value ? 'Druckgeräusch aus' : 'Druckgeräusch an',
            icon: Icon(stows.calcSound.value ? Icons.volume_up : Icons.volume_off),
            onPressed: () => setState(() {
              stows.calcSound.value = !stows.calcSound.value;
              if (stows.calcSound.value) _play('calcInit');
            }),
          ),
          PopupMenuButton<int>(
            tooltip: 'Nachkommastellen',
            icon: const Icon(Icons.pin_outlined),
            onSelected: (v) => setState(() {
              stows.calcDecimals.value = v;
              c.decimals = v < 0 ? null : v;
            }),
            itemBuilder: (_) => [
              for (final v in const [-1, 0, 1, 2, 3, 4])
                CheckedPopupMenuItem(
                  value: v,
                  checked: (c.decimals ?? -1) == v,
                  child: Text(v < 0 ? 'Gleitkomma' : '$v Nachkommastellen'),
                ),
            ],
          ),
          IconButton(tooltip: 'Streifen leeren', icon: const Icon(Icons.delete_sweep_outlined), onPressed: _clearTape),
          IconButton(tooltip: 'Streifen übernehmen (Tabelle, Dokument)', icon: const Icon(Icons.ios_share), onPressed: _share),
        ])],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            if (box.maxWidth > box.maxHeight * 1.1) {
              return Row(
                children: [
                  Expanded(flex: 4, child: _tape(cs)),
                  Expanded(flex: 5, child: Column(children: [_display(cs), Expanded(child: _keys(cs))])),
                ],
              );
            }
            return Column(
              children: [
                Expanded(flex: 4, child: _tape(cs)),
                _display(cs),
                Expanded(flex: 7, child: _keys(cs)),
              ],
            );
          },
        ),
      ),
    );
  }
}
