import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/dash/countdowns.dart';
import 'package:saber/data/dash/dash_defaults.dart';
import 'package:saber/data/dash/dash_layout.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/home/dash/dash_host.dart';
import 'package:saber/pages/home/dash/dash_registry.dart';

/// Feder-Widget „Countdown“: zählt bis zu einem Anlass herunter und danach hoch.
void registerDashCountdown() {
  DashRegistry.register(
    const DashWidgetType(
      id: DashTypes.countdown,
      name: 'Countdown',
      description: 'Tage bis zu einem Anlass (oder seitdem), gefüllt mit deinen Zeichen.',
      icon: Icons.hourglass_bottom,
      minW: 2,
      minH: 2,
      defW: 4,
      defH: 3,
      maxW: 12,
      maxH: 8,
      builder: _build,
    ),
  );
}

Widget _build(BuildContext context, DashHost host, DashItem item, DashSize size) => DashCountdownCard(key: ValueKey('countdown-${item.id}'));

/// Heutiger Tag; in Tests ersetzbar.
DateTime Function() dashCountdownNow = DateTime.now;

/// Vorschläge; jedes andere Emoji lässt sich dazuschreiben.
const countdownIcons = ['🚢', '⚓', '🏝️', '🌴', '🌊', '☀️', '🐠', '🍹', '✈️', '🧳', '🚗', '🚆', '🏕️', '⛰️', '❄️', '🎄', '🎂', '🎉', '🎁', '💍', '❤️', '🏠', '🔨', '🎓', '💼', '🎮', '🎵', '⚽', '🐶', '⭐'];

/// Zahl und Zusatz, z. B. ('12', 'Tage noch').
(String, String) countdownText(int days) => switch (days) {
  0 => ('Heute', 'ist es so weit'),
  1 => ('1', 'Tag noch'),
  -1 => ('1', 'Tag her'),
  > 0 => ('$days', 'Tage noch'),
  _ => ('${-days}', 'Tage her'),
};

class DashCountdownCard extends StatefulWidget {
  const DashCountdownCard({super.key});

  @override
  State<DashCountdownCard> createState() => _DashCountdownCardState();
}

class _DashCountdownCardState extends State<DashCountdownCard> {
  late final Timer _timer;
  final _pages = PageController();
  int _page = 0;

  @override
  void initState() {
    super.initState();
    stows.countdowns.addListener(_changed);
    _timer = Timer.periodic(const Duration(minutes: 5), (_) => _changed());
  }

  @override
  void dispose() {
    stows.countdowns.removeListener(_changed);
    _timer.cancel();
    _pages.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _edit([Countdown? old]) async {
    await showDialog<void>(
      context: context,
      useRootNavigator: false,
      builder: (_) => CountdownDialog(old: old),
    );
    _changed();
  }

  @override
  Widget build(BuildContext context) {
    final now = dashCountdownNow();
    final list = Countdowns.all(now);
    final scheme = Theme.of(context).colorScheme;
    return Card(
      key: const Key('dash-countdown'),
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: list.isEmpty
          ? Center(
              child: TextButton.icon(key: const Key('countdown-new'), onPressed: _edit, icon: const Icon(Icons.add), label: const Text('Countdown anlegen')),
            )
          : Stack(
              children: [
                PageView(
                  controller: _pages,
                  onPageChanged: (i) => setState(() => _page = i),
                  children: [for (final c in list) InkWell(key: Key('countdown-${c.id}'), onTap: () => _edit(c), child: _face(c, now, scheme))],
                ),
                Positioned(
                  right: 0,
                  top: 0,
                  child: IconButton(key: const Key('countdown-add'), tooltip: 'Weiterer Countdown', onPressed: _edit, icon: const Icon(Icons.add, size: 20)),
                ),
                if (list.length > 1)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 4,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < list.length; i++)
                          Container(
                            width: 6,
                            height: 6,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            decoration: BoxDecoration(shape: BoxShape.circle, color: i == _page ? scheme.primary : scheme.outlineVariant),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _face(Countdown c, DateTime now, ColorScheme scheme) {
    final (number, unit) = countdownText(c.daysFrom(now));
    final d = c.date;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (c.icons.isNotEmpty) ExcludeSemantics(child: _IconField(icons: c.icons)),
        Center(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: DecoratedBox(
                decoration: BoxDecoration(color: scheme.surface.withValues(alpha: 0.86), borderRadius: BorderRadius.circular(18)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(c.title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: scheme.onSurface)),
                      Text(number, style: TextStyle(fontSize: 56, height: 1.1, fontWeight: FontWeight.w800, color: scheme.primary)),
                      Text(unit, style: TextStyle(fontSize: 14, color: scheme.onSurface)),
                      Text('${d.day}.${d.month}.${d.year}', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Die gewählten Zeichen über die ganze Fläche verteilt, reihum und leicht versetzt.
class _IconField extends StatelessWidget {
  const _IconField({required this.icons});

  final List<String> icons;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const cell = 46.0;
      final cols = (box.maxWidth / cell).ceil().clamp(1, 40);
      final rows = (box.maxHeight / cell).ceil().clamp(1, 30);
      return Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          for (var y = 0; y < rows; y++)
            for (var x = 0; x < cols; x++)
              Positioned(
                left: x * cell + (y.isOdd ? cell / 2 : 0),
                top: y * cell + 2,
                child: Transform.rotate(
                  angle: ((x * 7 + y * 3) % 5 - 2) * 0.12,
                  child: Text(icons[(x + y * 3) % icons.length], style: const TextStyle(fontSize: 26)),
                ),
              ),
        ],
      );
    },
  );
}

/// Anlass anlegen, ändern oder löschen.
class CountdownDialog extends StatefulWidget {
  const CountdownDialog({super.key, this.old});

  final Countdown? old;

  @override
  State<CountdownDialog> createState() => _CountdownDialogState();
}

class _CountdownDialogState extends State<CountdownDialog> {
  late final _title = TextEditingController(text: widget.old?.title ?? '');
  final _more = TextEditingController();
  late final List<String> _icons = [...?widget.old?.icons];
  late DateTime? _date = widget.old?.date;

  @override
  void dispose() {
    _title.dispose();
    _more.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      useRootNavigator: false,
      initialDate: _date ?? dashCountdownNow(),
      firstDate: DateTime(1900),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) setState(() => _date = picked);
  }

  void _addTyped() {
    final typed = [for (final c in _more.text.characters) if (c.trim().isNotEmpty) c];
    setState(() => _icons.addAll([for (final c in typed) if (!_icons.contains(c)) c]));
    _more.clear();
  }

  void _save() {
    _addTyped();
    final title = _title.text.trim();
    final date = _date;
    if (title.isEmpty || date == null) return;
    Countdowns.save(Countdown(id: widget.old?.id ?? '${DateTime.now().microsecondsSinceEpoch}', title: title, date: date, icons: _icons), dashCountdownNow());
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final d = _date;
    final shown = [...countdownIcons, for (final i in _icons) if (!countdownIcons.contains(i)) i];
    return AlertDialog(
      title: Text(widget.old == null ? 'Neuer Countdown' : 'Countdown ändern'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                contextMenuBuilder: federContextMenu,
                key: const Key('countdown-title'),
                controller: _title,
                decoration: const InputDecoration(labelText: 'Anlass'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const Key('countdown-date'),
                onPressed: _pickDate,
                icon: const Icon(Icons.event),
                label: Text(d == null ? 'Datum wählen' : '${d.day}.${d.month}.${d.year}'),
              ),
              const SizedBox(height: 12),
              const Text('Zeichen, die das Widget füllen'),
              Wrap(
                spacing: 2,
                children: [
                  for (final i in shown)
                    FilterChip(
                      key: Key('countdown-icon-$i'),
                      label: Text(i, style: const TextStyle(fontSize: 20)),
                      showCheckmark: false,
                      selected: _icons.contains(i),
                      onSelected: (on) => setState(() => on ? _icons.add(i) : _icons.remove(i)),
                    ),
                ],
              ),
              TextField(
                contextMenuBuilder: federContextMenu,
                key: const Key('countdown-more'),
                controller: _more,
                decoration: const InputDecoration(labelText: 'Weitere Emojis eintippen'),
                onSubmitted: (_) => _addTyped(),
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (widget.old != null)
          TextButton(
            key: const Key('countdown-delete'),
            onPressed: () {
              Countdowns.remove(widget.old!.id, dashCountdownNow());
              Navigator.pop(context);
            },
            child: const Text('Löschen'),
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
        FilledButton(key: const Key('countdown-save'), onPressed: _save, child: const Text('Speichern')),
      ],
    );
  }
}
