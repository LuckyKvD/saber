import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/dash/dash_defaults.dart';
import 'package:saber/data/dash/dash_layout.dart';
import 'package:saber/data/dash/quotes.dart';
import 'package:saber/data/net/net_policy.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/home/dash/dash_host.dart';
import 'package:saber/pages/home/dash/dash_registry.dart';

/// Feder-Widget „Kurse“: bis zu drei Wertpapiere nach ISIN mit Verlauf über einen Monat.
void registerDashQuotes() {
  DashRegistry.register(
    const DashWidgetType(
      id: DashTypes.kurse,
      name: 'Kurse',
      description: 'Bis zu drei Wertpapiere (ISIN) mit Kurs und Verlauf über einen Monat.',
      icon: Icons.show_chart,
      minW: 3,
      minH: 2,
      defW: 4,
      defH: 4,
      maxW: 12,
      maxH: 8,
      builder: _build,
    ),
  );
}

Widget _build(BuildContext context, DashHost host, DashItem item, DashSize size) => DashQuotesCard(key: ValueKey('kurse-${item.id}'));

/// Zahl in deutscher Schreibweise.
String quoteNumber(double v) => v.toStringAsFixed(v.abs() < 1 ? 4 : 2).replaceAll('.', ',');

String quotePercent(double v) => '${v >= 0 ? '+' : ''}${v.toStringAsFixed(1).replaceAll('.', ',')} %';

class DashQuotesCard extends StatefulWidget {
  const DashQuotesCard({super.key});

  @override
  State<DashQuotesCard> createState() => _DashQuotesCardState();
}

class _DashQuotesCardState extends State<DashQuotesCard> {
  final _quotes = <String, Quote>{};
  final _failed = <String>{};
  String? _hint;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    stows.quotes.addListener(_reload);
    _timer = Timer.periodic(const Duration(minutes: 15), (_) => unawaited(_load()));
    unawaited(_load());
  }

  @override
  void dispose() {
    stows.quotes.removeListener(_reload);
    _timer.cancel();
    super.dispose();
  }

  void _reload() => unawaited(_load());

  /// [asked]: vom Nutzer ausgelöst; dann darf Feder wegen Roaming nachfragen.
  Future<void> _load({bool asked = false}) async {
    final list = Quotes.all();
    if (mounted) setState(() {});
    if (list.isEmpty) return;
    final String? blocked = asked
        ? await NetPolicy.gate('Der Kursabruf', bytes: 50000)
        : (NetPolicy.darfJetztUebertragen(bytes: 50000, background: false).wait == null ? null : 'Kurse warten auf ein erlaubtes Netz.');
    if (!mounted) return;
    setState(() => _hint = blocked);
    if (blocked != null) return;
    for (final s in list) {
      Quote? q;
      try {
        q = await Quotes.quote(s.symbol);
      } on Object {
        q = null;
      }
      if (!mounted) return;
      setState(() {
        if (q == null) {
          _failed.add(s.symbol);
        } else {
          _failed.remove(s.symbol);
          _quotes[s.symbol] = q;
        }
      });
    }
  }

  Future<void> _edit() async {
    await showDialog<void>(context: context, useRootNavigator: false, builder: (_) => const QuotesDialog());
    if (mounted) await _load(asked: true);
  }

  @override
  Widget build(BuildContext context) {
    final list = Quotes.all();
    final theme = Theme.of(context);
    if (list.isEmpty) {
      return Center(
        child: FilledButton.tonalIcon(key: const Key('kurse-add'), onPressed: () => unawaited(_edit()), icon: const Icon(Icons.add), label: const Text('Wertpapier hinzufügen')),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 4, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(_hint ?? 'Verlauf 1 Monat · Yahoo Finance, verzögert', maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelSmall)),
              IconButton(tooltip: 'Kurse neu laden', visualDensity: VisualDensity.compact, iconSize: 18, icon: const Icon(Icons.refresh), onPressed: () => unawaited(_load(asked: true))),
              IconButton(key: const Key('kurse-edit'), tooltip: 'Wertpapiere ändern', visualDensity: VisualDensity.compact, iconSize: 18, icon: const Icon(Icons.edit_outlined), onPressed: () => unawaited(_edit())),
            ],
          ),
          for (final s in list) Expanded(child: _row(context, s, _quotes[s.symbol])),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, Security s, Quote? q) {
    final theme = Theme.of(context);
    Color tone(double? v) => v == null ? theme.colorScheme.onSurface : (v >= 0 ? const Color(0xFF2E9E5B) : const Color(0xFFD64545));
    final day = q?.dayChange, month = q?.monthChange;
    return LayoutBuilder(
      builder: (context, box) => Row(
        children: [
          Expanded(
            flex: 3,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.name.length > 28 ? '${s.name.substring(0, 27)}…' : s.name, style: theme.textTheme.titleSmall),
                  Text(q == null ? (_failed.contains(s.symbol) ? 'Kurs nicht abrufbar' : '…') : '${quoteNumber(q.price)} ${q.currency}', style: theme.textTheme.titleMedium),
                  if (q != null)
                    Text.rich(
                      TextSpan(
                        style: theme.textTheme.labelMedium,
                        children: [
                          if (day != null) TextSpan(text: 'Tag ${quotePercent(day)}   ', style: TextStyle(color: tone(day))),
                          if (month != null) TextSpan(text: 'Monat ${quotePercent(month)}', style: TextStyle(color: tone(month))),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (q != null && q.closes.length > 1 && box.maxWidth > 220)
            Expanded(
              flex: 2,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 6, 4),
                child: CustomPaint(key: Key('kurse-chart-${s.isin}'), painter: _Line(q.closes, tone(month)), child: const SizedBox.expand()),
              ),
            ),
        ],
      ),
    );
  }
}

class _Line extends CustomPainter {
  _Line(this.values, this.color);
  final List<double> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    var low = values.first, high = values.first;
    for (final v in values) {
      if (v < low) low = v;
      if (v > high) high = v;
    }
    final span = high == low ? 1.0 : high - low;
    final path = Path();
    for (final (i, v) in values.indexed) {
      final x = size.width * i / (values.length - 1);
      final y = size.height * (1 - (v - low) / span);
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_Line old) => old.values != values || old.color != color;
}

/// Wertpapiere hinzufügen und entfernen.
class QuotesDialog extends StatefulWidget {
  const QuotesDialog({super.key});

  @override
  State<QuotesDialog> createState() => _QuotesDialogState();
}

class _QuotesDialogState extends State<QuotesDialog> {
  final _isin = TextEditingController();
  String? _error;
  var _busy = false;

  @override
  void dispose() {
    _isin.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final isin = _isin.text.replaceAll(' ', '').toUpperCase();
    if (!Quotes.validIsin(isin)) {
      setState(() => _error = 'Das ist keine gültige ISIN (12 Zeichen, z. B. DE000…).');
      return;
    }
    if (Quotes.all().any((s) => s.isin == isin)) {
      setState(() => _error = 'Schon in der Liste.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      error = await NetPolicy.gate('Die Wertpapiersuche', bytes: 20000);
      if (error == null) {
        final found = await Quotes.find(isin);
        if (found == null) {
          error = 'Zu dieser ISIN wurde nichts gefunden.';
        } else {
          Quotes.save([...Quotes.all(), found]);
          _isin.clear();
        }
      }
    } on Object {
      error = 'Die Suche hat nicht geklappt. Netz prüfen und noch einmal versuchen.';
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = Quotes.all();
    return AlertDialog(
      title: const Text('Wertpapiere'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final s in list)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(s.name),
                  subtitle: Text('${s.isin} · ${s.symbol}'),
                  trailing: IconButton(
                    tooltip: 'Entfernen',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => setState(() => Quotes.save([for (final x in list) if (x.isin != s.isin) x])),
                  ),
                ),
              if (list.length < Quotes.max)
                TextField(
                  key: const Key('kurse-isin'),
                  controller: _isin,
                  contextMenuBuilder: federContextMenu,
                  textCapitalization: TextCapitalization.characters,
                  autocorrect: false,
                  decoration: InputDecoration(labelText: 'ISIN', errorText: _error, errorMaxLines: 3),
                  onSubmitted: (_) => unawaited(_add()),
                )
              else
                const Text('Höchstens drei Wertpapiere.'),
              const SizedBox(height: 8),
              const Text('Kurse von Yahoo Finance; dorthin geht nur die ISIN bzw. das Börsenkürzel.'),
            ],
          ),
        ),
      ),
      actions: [
        if (list.length < Quotes.max) TextButton(key: const Key('kurse-save'), onPressed: _busy ? null : () => unawaited(_add()), child: Text(_busy ? 'Suche …' : 'Hinzufügen')),
        FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Fertig')),
      ],
    );
  }
}
