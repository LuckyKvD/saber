import 'package:material_ui/material_ui.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/usage/usage_model.dart';
import 'package:saber/data/usage/usage_tariff.dart';
import 'package:saber/pages/usage/usage_forms.dart';

/// Ein Tarif samt Preisen, Abschlägen, Boni und (bei Gas und Strom) Vertragsdaten.
class UsageTariffEditPage extends StatefulWidget {
  const UsageTariffEditPage({super.key, required this.repo, this.tariff, this.group = UsageGroup.power});
  final MoveRepo repo;
  final Tariff? tariff;
  final UsageGroup group;

  @override
  State<UsageTariffEditPage> createState() => _UsageTariffEditPageState();
}

class _UsageTariffEditPageState extends State<UsageTariffEditPage> {
  late final Tariff? _old = widget.tariff;
  late final UsageGroup _group = _old?.group ?? widget.group;
  late final _provider = TextEditingController(text: _old?.provider);
  late var _from = _old?.from ?? usageDay(DateTime.now().year, 1, 1);
  late var _to = _old?.to;
  late var _gross = _old?.gross ?? true;
  late var _tax = [...?_old?.tax];
  late final _components = [...?_old?.components];
  late var _feed = [...?_old?.feedPrice];
  late var _installments = [...?_old?.installments];
  late final _dueDay = TextEditingController(text: '${_old?.dueDay ?? 1}');
  late final _unpaid = TextEditingController(text: (_old?.unpaid ?? const []).map((k) => '${k.substring(5)}.${k.substring(0, 4)}').join(', '));
  late final _boni = [...?_old?.boni];
  late var _billingDay = _old?.billingDay;

  late final Contract _c = _old?.contract ?? const Contract();
  late var _end = _c.end, _start = _c.start, _fixed = _c.fixedLastDay, _priceUntil = _c.priceUntil, _cancelled = _c.cancelled;
  late var _confirmed = _c.confirmed;
  late final _months = TextEditingController(text: _c.minMonths?.toString());
  late final _notice = TextEditingController(text: _c.notice?.toString());
  late var _noticeUnit = _c.noticeUnit;
  late final _renew = TextEditingController(text: _c.renew?.toString());
  late var _renewUnit = _c.renewUnit;
  late final _note = TextEditingController(text: _c.note);

  bool get _cents => _group != UsageGroup.water;
  String get _unit => _group == UsageGroup.water ? 'm³' : 'kWh';

  @override
  void initState() {
    super.initState();
    if (_old == null) {
      _tax = [Change(null, _group == UsageGroup.water ? 7 : 19)];
      _components.addAll([
        PriceComponent(name: _group == UsageGroup.water ? 'Trinkwasser' : 'Arbeitspreis'),
        const PriceComponent(name: 'Grundpreis', perYear: true),
      ]);
    }
  }

  List<String> _months0(String text) => [
    for (final m in RegExp(r'(\d{1,2})\.(\d{4})').allMatches(text)) '${m[2]}-${m[1]!.padLeft(2, '0')}',
  ];

  Future<void> _save() async {
    final t = Tariff(
      id: _old?.id ?? DateTime.now().microsecondsSinceEpoch.toRadixString(36),
      group: _group,
      provider: _provider.text.trim(),
      from: _from,
      to: _to,
      gross: _gross,
      tax: _tax,
      components: _components,
      feedPrice: _feed,
      installments: _installments,
      dueDay: (int.tryParse(_dueDay.text.trim()) ?? 1).clamp(1, 31),
      unpaid: _months0(_unpaid.text),
      boni: _boni,
      payments: _old?.payments ?? const [],
      carryOn: _old?.carryOn ?? false,
      billingDay: _billingDay,
      contract: _group == UsageGroup.water
          ? Contract(note: _c.note)
          : Contract(
              end: _end,
              start: _start,
              minMonths: int.tryParse(_months.text.trim()),
              notice: int.tryParse(_notice.text.trim()),
              noticeUnit: _noticeUnit,
              renew: int.tryParse(_renew.text.trim()),
              renewUnit: _renewUnit,
              fixedLastDay: _fixed,
              priceUntil: _priceUntil,
              note: _note.text.trim(),
              cancelled: _cancelled,
              confirmed: _confirmed,
              // Neues Enddatum: eine frühere Entscheidung „behalten“ gilt nicht weiter.
              kept: _end == _c.end && _start == _c.start ? _c.kept : const [],
            ),
    );
    await widget.repo.saveTariff(t);
    if (mounted) Navigator.of(context).pop();
  }

  Widget _title(String t) => Padding(padding: const EdgeInsets.only(top: 16, bottom: 4), child: Text(t, style: Theme.of(context).textTheme.titleMedium));

  Widget _component(int i) {
    final c = _components[i];
    void set({List<Change>? values, List<Change>? tax, double? share, String? name, bool? perYear}) => setState(
      () => _components[i] = PriceComponent(name: name ?? c.name, perYear: perYear ?? c.perYear, values: values ?? c.values, tax: tax ?? c.tax, share: share ?? c.share),
    );
    final suffix = c.perYear ? '€ je Jahr' : (_cents ? 'ct je kWh' : '€ je m³');
    return Card.outlined(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: TextFormField(initialValue: c.name, decoration: const InputDecoration(labelText: 'Bezeichnung'), onChanged: (v) => set(name: v)),
                ),
                IconButton(tooltip: 'Bestandteil entfernen', icon: const Icon(Icons.delete_outline), onPressed: () => setState(() => _components.removeAt(i))),
              ],
            ),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Fester Betrag je Jahr'), value: c.perYear, onChanged: (v) => set(perYear: v)),
            ChangeList(label: 'Preis', suffix: suffix, scale: !c.perYear && _cents ? 100 : 1, values: c.values, onChanged: (v) => set(values: v)),
            ChangeList(label: 'Eigener Steuersatz (sonst der des Tarifs)', suffix: '%', values: c.tax, onChanged: (v) => set(tax: v)),
            if (!c.perYear && _group == UsageGroup.water)
              TextFormField(
                initialValue: plain(c.share),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Anteil der Menge in % (100 = ohne Abzug)'),
                onChanged: (v) => _components[i] = PriceComponent(name: _components[i].name, perYear: false, values: _components[i].values, tax: _components[i].tax, share: parseReadingValue(v) ?? 100),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _bonus() async {
    final amount = TextEditingController();
    DateTime? day;
    var onBill = false;
    final ok = await showDialog<bool>(
      useRootNavigator: false,
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: const Text('Bonus'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              textField(amount, 'Betrag in €', number: true),
              DayTile(label: 'Erwartet am', value: day, onChanged: (x) => set(() => day = x)),
              SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Wird in der Jahresrechnung verrechnet'), value: onBill, onChanged: (v) => set(() => onBill = v)),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Abbrechen')),
            FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Übernehmen')),
          ],
        ),
      ),
    );
    final v = parseReadingValue(amount.text);
    if (ok == true && v != null && day != null) setState(() => _boni.add(Bonus(amount: v, day: day!, onBill: onBill)));
  }

  Widget _units(String value, ValueChanged<String> onChanged, Map<String, String> items) => DropdownButton<String>(
    value: items.containsKey(value) ? value : items.keys.first,
    items: [for (final e in items.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
    onChanged: (v) => setState(() => onChanged(v!)),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text('${_old == null ? 'Neuer Tarif' : 'Tarif'}: ${_group.label}'),
      actions: [TextButton(key: const Key('usage-tariff-save'), onPressed: _save, child: const Text('Speichern'))],
    ),
    body: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 120),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          textField(_provider, 'Anbieter'),
          DayTile(label: 'Gültig von', value: _from, optional: false, onChanged: (d) => setState(() => _from = d ?? _from)),
          DayTile(label: 'Gültig bis', value: _to, onChanged: (d) => setState(() => _to = d)),
          DayTile(label: 'Abrechnungsstichtag (Erinnerung ans Ablesen)', value: _billingDay, onChanged: (d) => setState(() => _billingDay = d)),
          _title('Preise'),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Preise inklusive Steuer (brutto)'), value: _gross, onChanged: (v) => setState(() => _gross = v)),
          ChangeList(label: 'Steuersatz', suffix: '%', values: _tax, onChanged: (v) => setState(() => _tax = v)),
          for (var i = 0; i < _components.length; i++) KeyedSubtree(key: ValueKey('c$i-${_components.length}'), child: _component(i)),
          TextButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Preisbestandteil'),
            onPressed: () => setState(() => _components.add(const PriceComponent(name: 'Bestandteil'))),
          ),
          if (_group == UsageGroup.power) ChangeList(label: 'Vergütung für Einlieferung', suffix: 'ct je $_unit', scale: 100, values: _feed, onChanged: (v) => setState(() => _feed = v)),
          _title('Abschläge und Boni'),
          if (_old?.payments.isNotEmpty ?? false)
            Text('${_old!.payments.length} importierte Zahlungen ersetzen den Abschlagsplan darunter.'),
          ChangeList(label: 'Abschlag', suffix: '€', values: _installments, onChanged: (v) => setState(() => _installments = v)),
          textField(_dueDay, 'Zahlungstag im Monat', number: true),
          textField(_unpaid, 'Nicht gezahlte Monate (MM.JJJJ, mit Komma)'),
          for (var i = 0; i < _boni.length; i++)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('Bonus ${usageNumber(_boni[i].amount)} € am ${usageDate(_boni[i].day)}'),
              subtitle: Text('${_boni[i].onBill ? 'wird verrechnet' : 'wird ausgezahlt'} · Haken = erhalten'),
              value: _boni[i].received,
              secondary: IconButton(tooltip: 'Löschen', icon: const Icon(Icons.delete_outline), onPressed: () => setState(() => _boni.removeAt(i))),
              onChanged: (v) => setState(() {
                final b = _boni[i];
                _boni[i] = Bonus(amount: b.amount, day: b.day, onBill: b.onBill, received: v ?? false);
              }),
            ),
          TextButton.icon(icon: const Icon(Icons.add), label: const Text('Bonus'), onPressed: _bonus),
          if (_group != UsageGroup.water) ...[
            _title('Vertrag und Kündigung'),
            DayTile(label: 'Vertragsende', value: _end, onChanged: (d) => setState(() => _end = d)),
            const Text('Ohne Enddatum rechnet Feder aus Beginn und Mindestlaufzeit („berechnet“).'),
            DayTile(label: 'Beginn', value: _start, onChanged: (d) => setState(() => _start = d)),
            textField(_months, 'Mindestlaufzeit in Monaten', number: true),
            Row(
              children: [
                Expanded(child: textField(_notice, 'Kündigungsfrist', number: true)),
                const SizedBox(width: 8),
                _units(_noticeUnit, (v) => _noticeUnit = v, const {'d': 'Tage', 'w': 'Wochen', 'm': 'Monate'}),
              ],
            ),
            Row(
              children: [
                Expanded(child: textField(_renew, 'Verlängerung um', number: true)),
                const SizedBox(width: 8),
                _units(_renewUnit, (v) => _renewUnit = v, const {'m': 'Monate', 'd': 'Tage', 'u': 'unbefristet'}),
              ],
            ),
            DayTile(label: 'Fester letzter Kündigungstag laut Anbieter', value: _fixed, onChanged: (d) => setState(() => _fixed = d)),
            DayTile(label: 'Preis garantiert bis', value: _priceUntil, onChanged: (d) => setState(() => _priceUntil = d)),
            DayTile(label: 'Gekündigt am', value: _cancelled, onChanged: (d) => setState(() => _cancelled = d)),
            if (_cancelled != null) SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Bestätigung erhalten'), value: _confirmed, onChanged: (v) => setState(() => _confirmed = v)),
            textField(_note, 'Notiz zum Vertrag'),
          ],
        ],
      ),
    ),
  );
}
