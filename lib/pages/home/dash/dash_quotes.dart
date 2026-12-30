import 'dart:async';
import 'dart:math' as math;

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
          for (final (i, s) in list.indexed) Expanded(child: _row(context, s, _quotes[s.symbol], _accents[i % _accents.length])),
        ],
      ),
    );
  }

  static const _accents = [Color(0xFF3B82F6), Color(0xFFF59E0B), Color(0xFFA855F7)];

  /// Eine Karte je Wertpapier: farbiger Rand, großer Kurs, Verlauf als Fläche über die ganze Breite.
  Widget _row(BuildContext context, Security s, Quote? q, Color accent) {
    final theme = Theme.of(context);
    Color tone(double? v) => v == null ? theme.colorScheme.onSurfaceVariant : (v >= 0 ? const Color(0xFF16A34A) : const Color(0xFFDC2626));
    final day = q?.dayChange, month = q?.monthChange;
    Widget pill(String text, double v) => Container(
      margin: const EdgeInsets.only(left: 6),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: tone(v), borderRadius: BorderRadius.circular(10)),
      child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
    );
    return Container(
      margin: const EdgeInsets.only(top: 6, right: 6),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [accent.withValues(alpha: 0.20), accent.withValues(alpha: 0.04)]),
      ),
      child: Stack(
        children: [
          Positioned(left: 0, top: 0, bottom: 0, width: 5, child: ColoredBox(color: accent)),
          if (q != null && q.closes.length > 1)
            Positioned(
              left: 5,
              right: 0,
              bottom: 0,
              top: 18,
              child: Opacity(
                opacity: 0.55,
                child: CustomPaint(key: Key('kurse-chart-${s.isin}'), painter: _Line(q.closes, tone(month))),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 8, 4),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(s.name.length > 28 ? '${s.name.substring(0, 27)}…' : s.name, style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(q == null ? (_failed.contains(s.symbol) ? 'Kurs nicht abrufbar' : '…') : '${quoteNumber(q.price)} ${q.currency}', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                      if (day != null) pill('Tag ${quotePercent(day)}', day),
                      if (month != null) pill('Monat ${quotePercent(month)}', month),
                    ],
                  ),
                  if (q != null && q.closes.length > 1)
                    Text('Tief ${quoteNumber(q.closes.reduce(math.min))} · Hoch ${quoteNumber(q.closes.reduce(math.max))}', style: theme.textTheme.labelSmall),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Verlauf als gefüllte Fläche mit Punkt am aktuellen Stand.
class _Line extends CustomPainter {
  _Line(this.values, this.color);
  final List<double> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final low = values.reduce(math.min), high = values.reduce(math.max);
    final span = high == low ? 1.0 : high - low;
    final path = Path();
    var last = Offset.zero;
    for (final (i, v) in values.indexed) {
      // Rechts und oben etwas Luft für den Punkt.
      last = Offset((size.width - 8) * i / (values.length - 1), 6 + (size.height - 10) * (1 - (v - low) / span));
      i == 0 ? path.moveTo(last.dx, last.dy) : path.lineTo(last.dx, last.dy);
    }
    final area = Path.from(path)
      ..lineTo(last.dx, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(area, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [color.withValues(alpha: 0.45), color.withValues(alpha: 0)]).createShader(Offset.zero & size));
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 2.5,
    );
    canvas.drawCircle(last, 4, Paint()..color = color);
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
