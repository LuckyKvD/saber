import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/weather/weather_warn_widgets.dart';
import 'package:saber/data/agenda_widget.dart';
import 'package:saber/data/crypto/feder_session.dart';
import 'package:saber/data/dash/dash_defaults.dart';
import 'package:saber/data/dash/dash_layout.dart';
import 'package:saber/data/launcher/widget_host_api.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_badge.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/components/weather/weather_detail.dart';
import 'package:saber/data/weather/weather_service.dart';
import 'package:saber/pages/home/dash/dash_android_widget.dart';
import 'package:saber/pages/home/dash/dash_host.dart';
import 'package:saber/pages/home/dash/dash_registry.dart';
import 'package:saber/pages/home/dash/dash_util.dart';
import 'package:saber/pages/home/dash/dash_widgets.dart' show DashCard;
import 'package:saber/pages/mail/mail_home.dart';

/// Weitere Widget-Typen: Agenda (Termine und Aufgaben gemischt), E-Mail, Wetter mit 3-Tage-Vorhersage
/// und das Wechsel-Widget, das reihum andere Widgets zeigt.
void registerDashExtra() {
  DashRegistry.register(
    const DashWidgetType(
      id: DashTypes.agenda,
      name: 'Agenda',
      description: 'Termine und Aufgaben der nächsten Tage gemischt, nach Tagen gruppiert.',
      icon: Icons.view_agenda_outlined,
      minW: 3,
      minH: 2,
      defW: 4,
      defH: 6,
      maxW: 12,
      maxH: 14,
      builder: _agenda,
    ),
  );
  DashRegistry.register(
    const DashWidgetType(
      id: DashTypes.mail,
      name: 'E-Mail',
      description: 'Die neuesten Mails aus dem Sammeleingang; Antippen öffnet das Postfach.',
      icon: Icons.mail_outline,
      minW: 3,
      minH: 2,
      defW: 4,
      defH: 5,
      maxW: 12,
      maxH: 14,
      builder: _mail,
      settings: _mailSettings,
    ),
  );
  DashRegistry.register(
    const DashWidgetType(
      id: DashTypes.wetter,
      name: 'Wetter',
      description: 'Aktuelles Wetter und Vorhersage der nächsten 3 Tage mit Symbolen. Antippen öffnet Stunden und 14 Tage.',
      icon: Icons.wb_sunny_outlined,
      minW: 2,
      minH: 1,
      defW: 4,
      defH: 4,
      maxW: 12,
      maxH: 8,
      builder: _wetter,
    ),
  );
  DashRegistry.register(
    const DashWidgetType(
      id: DashTypes.wechsel,
      name: 'Wechsel-Widget',
      description: 'Zeigt reihum gewählte Widgets (z. B. Anrufe und E-Mails); Wechselzeit einstellbar, Antippen hält an.',
      icon: Icons.autorenew,
      minW: 3,
      minH: 1,
      defW: 4,
      defH: 5,
      maxW: 12,
      maxH: 14,
      builder: _wechsel,
      settings: _wechselSettings,
    ),
  );
}

Padding _hint(String text) => Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 8), child: Text(text));

int _int(Map<String, dynamic> s, String k, int def) {
  final v = s[k];
  return v is int ? v : def;
}

// ================================================================== Agenda

/// Eine Zeile der Agenda: Termin oder Aufgabe.
class AgendaEntry {
  const AgendaEntry({required this.key, required this.group, this.event, this.task});

  /// Sortierzeit.
  final DateTime key;

  /// Tagesüberschrift („Überfällig“, „Heute · KW 49“ …).
  final String group;
  final DavEvent? event;
  final DavTask? task;

  bool get isTask => task != null;
}

/// Termine und Aufgaben gemischt nach Zeit. Überfällige Aufgaben stehen zuerst, danach die Tage.
/// Aufgaben ohne Uhrzeit stehen hinter den Terminen ihres Tages; Aufgaben ohne Datum fehlen.
List<AgendaEntry> agendaEntries(List<DavEvent> events, List<DavTask> tasks, DateTime now, {int days = 7}) {
  final today = dashDay(now);
  final end = DateTime(today.year, today.month, today.day + days);
  final out = <AgendaEntry>[];
  for (final e in events) {
    final day = dashDay(e.start);
    // Laufende mehrtägige Termine zählen für heute.
    final shown = day.isBefore(today) && e.end.isAfter(now) ? today : day;
    if (shown.isBefore(today) || !shown.isBefore(end)) continue;
    out.add(AgendaEntry(key: e.allDay ? shown : (day.isBefore(today) ? today : e.start), group: AgendaWidget.group(shown, now), event: e));
  }
  for (final t in tasks) {
    final due = t.due;
    if (due == null) continue;
    final day = dashDay(due);
    if (!day.isBefore(end)) continue;
    if (day.isBefore(today)) {
      out.add(AgendaEntry(key: due, group: 'Überfällig', task: t));
    } else {
      final key = t.dueHasTime ? due : DateTime(day.year, day.month, day.day, 23, 59);
      out.add(AgendaEntry(key: key, group: AgendaWidget.group(day, now), task: t));
    }
  }
  out.sort((a, b) {
    final ao = a.group == 'Überfällig' ? 0 : 1, bo = b.group == 'Überfällig' ? 0 : 1;
    if (ao != bo) return ao - bo;
    return a.key.compareTo(b.key);
  });
  return out;
}

Widget _agenda(BuildContext context, DashHost host, DashItem item, DashSize size) {
  final cs = Theme.of(context).colorScheme;
  final now = DateTime.now();
  final list = agendaEntries(host.events, host.tasks, now);
  const icon = Icons.view_agenda_outlined;
  if (!host.nextcloudChosen) {
    return DashCard(icon: icon, title: 'Agenda', child: ListTile(leading: const Icon(Icons.add_circle_outline), title: const Text('Kalender und Aufgabenlisten wählen'), onTap: host.chooseSources));
  }
  if (size.compact) {
    final next = list.where((e) => e.isTask || e.event!.allDay || !e.event!.end.isBefore(now)).firstOrNull;
    final nEv = list.where((e) => !e.isTask).length, nTa = list.where((e) => e.isTask).length;
    return DashCard(
      icon: icon,
      title: 'Agenda',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 12, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('$nEv Termin${nEv == 1 ? '' : 'e'} · $nTa Aufgabe${nTa == 1 ? '' : 'n'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium),
            if (next != null) Text(next.isTask ? next.task!.title : next.event!.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }
  final rows = <Widget>[];
  String? last;
  for (final e in list) {
    if (e.group != last) {
      last = e.group;
      rows.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(e.group, style: TextStyle(color: e.group == 'Überfällig' ? cs.error : cs.primary, fontWeight: FontWeight.w600)),
        ),
      );
    }
    if (e.isTask) {
      final t = e.task!;
      rows.add(
        ListTile(
          dense: true,
          visualDensity: VisualDensity.compact,
          leading: SizedBox(
            width: 104,
            child: Row(
              children: [
                InkResponse(
                  key: Key('agenda-task-check-${t.uid ?? t.title}'),
                  onTap: () => host.completeTask(t),
                  radius: 18,
                  child: Icon(Icons.check_box_outline_blank, size: 20, color: t.shownColor == null ? null : Color(t.shownColor!)),
                ),
                if (t.dueHasTime) Flexible(child: Padding(padding: const EdgeInsets.only(left: 4), child: Text('${dashTwo(t.due!.hour)}:${dashTwo(t.due!.minute)}', style: const TextStyle(fontSize: 12), maxLines: 1, overflow: TextOverflow.ellipsis))),
              ],
            ),
          ),
          title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          onTap: () => host.editTask(t),
        ),
      );
    } else {
      final ev = e.event!;
      rows.add(
        ListTile(
          dense: true,
          visualDensity: VisualDensity.compact,
          leading: SizedBox(
            width: 72,
            child: Row(
              children: [
                if (ev.shownColor != null)
                  Container(key: Key('agenda-event-color-${ev.title}'), width: 4, height: 28, margin: const EdgeInsets.only(right: 6), decoration: BoxDecoration(color: Color(ev.shownColor!), borderRadius: BorderRadius.circular(2))),
                Flexible(child: Text(ev.allDay ? 'ganztägig' : '${dashTwo(ev.start.hour)}:${dashTwo(ev.start.minute)}', maxLines: 1, overflow: TextOverflow.ellipsis)),
              ],
            ),
          ),
          title: Text(ev.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: (ev.location ?? '').isEmpty ? null : Text(ev.location!, maxLines: 1, overflow: TextOverflow.ellipsis),
          onTap: () => host.editEvent(ev),
        ),
      );
    }
  }
  return DashCard(
    icon: icon,
    title: 'Agenda',
    child: rows.isEmpty
        ? _hint('Nichts anstehend.')
        : Scrollbar(child: ListView.builder(padding: const EdgeInsets.only(bottom: 8), itemCount: rows.length, itemBuilder: (_, i) => rows[i])),
  );
}

// ==================================================================== Mail

/// Was das Mail-Widget anzeigt.
class DashMailData {
  const DashMailData({this.locked = false, this.noAccounts = false, this.items = const [], this.unread = 0});
  final bool locked, noAccounts;
  final List<MailHeader> items;
  final int unread;
}

/// Liest den Sammeleingang (für Tests austauschbar). Kein Netz, nur die lokale Mail-Datenbank.
Future<DashMailData> Function(int n, bool unreadOnly) dashMailLoad = _defaultMailLoad;

Future<DashMailData> _defaultMailLoad(int n, bool unreadOnly) async {
  if (!FederSession.isUnlocked) return const DashMailData(locked: true);
  final accounts = await MailAccounts.load();
  if (accounts.isEmpty) return const DashMailData(noAccounts: true);
  final unified = [for (final a in accounts) if (a.inUnified) a.id];
  final ids = unified.isEmpty ? [for (final a in accounts) a.id] : unified;
  final db = await MailDb.instance();
  return DashMailData(
    items: db.unifiedInbox(ids, limit: n, filter: unreadOnly ? MailFilter.unread : MailFilter.all),
    unread: db.unifiedCount(ids, filter: MailFilter.unread),
  );
}

/// „14:30“ für heute, sonst „08.12.“.
String dashMailTime(DateTime d, DateTime now) =>
    dashDay(d) == dashDay(now) ? '${dashTwo(d.hour)}:${dashTwo(d.minute)}' : '${dashTwo(d.day)}.${dashTwo(d.month)}.';

Widget _mail(BuildContext context, DashHost host, DashItem item, DashSize size) =>
    DashMailCard(key: ValueKey('mail-${item.id}'), anzahl: _int(item.settings, 'anzahl', 8), unreadOnly: item.settings['ungelesen'] == true, size: size);

class DashMailCard extends StatefulWidget {
  const DashMailCard({super.key, required this.anzahl, required this.unreadOnly, required this.size});

  final int anzahl;
  final bool unreadOnly;
  final DashSize size;

  @override
  State<DashMailCard> createState() => _DashMailCardState();
}

class _DashMailCardState extends State<DashMailCard> {
  DashMailData? _data;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    // Die Datenbank liegt lokal: ein Blick pro Minute genügt, dazu bei jeder neuen Ungelesen-Zahl.
    _timer = Timer.periodic(const Duration(seconds: 60), (_) => unawaited(_load()));
    MailBadge.unread.addListener(_onBadge);
  }

  @override
  void didUpdateWidget(DashMailCard old) {
    super.didUpdateWidget(old);
    if (old.anzahl != widget.anzahl || old.unreadOnly != widget.unreadOnly) unawaited(_load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    MailBadge.unread.removeListener(_onBadge);
    super.dispose();
  }

  void _onBadge() => unawaited(_load());

  Future<void> _load() async {
    DashMailData d;
    try {
      d = await dashMailLoad(widget.anzahl, widget.unreadOnly);
    } on Object {
      d = const DashMailData(locked: true);
    }
    if (mounted) setState(() => _data = d);
  }

  Future<void> _open() => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => Scaffold(appBar: AppBar(title: const Text('E-Mail')), body: const MailHome())),
  );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final d = _data;
    const icon = Icons.mail_outline;
    if (d == null) return const DashCard(icon: icon, title: 'E-Mail', child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
    if (d.locked) return DashCard(key: const Key('dash-mail'), icon: icon, title: 'E-Mail', child: _hint('Feder ist gesperrt oder die Mail-Datenbank ist nicht lesbar.'));
    if (d.noAccounts) return DashCard(key: const Key('dash-mail'), icon: icon, title: 'E-Mail', child: ListTile(leading: const Icon(Icons.add_circle_outline), title: const Text('Postfach einrichten'), onTap: _open));
    final now = DateTime.now();
    final badge = d.unread > 0
        ? Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
              decoration: BoxDecoration(color: cs.primary, borderRadius: BorderRadius.circular(10)),
              child: Text('${d.unread}', style: TextStyle(fontSize: 11, color: cs.onPrimary)),
            ),
          )
        : null;
    if (widget.size.compact) {
      final first = d.items.firstOrNull;
      return DashCard(
        key: const Key('dash-mail'),
        icon: icon,
        title: 'E-Mail',
        trailing: badge,
        child: InkWell(
          onTap: _open,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 12, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(d.unread == 0 ? 'Keine ungelesenen Mails' : '${d.unread} ungelesen', maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium),
                if (first != null) Text('${first.fromLabel}: ${first.subject}', maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
        ),
      );
    }
    return DashCard(
      key: const Key('dash-mail'),
      icon: icon,
      title: 'E-Mail',
      trailing: badge,
      child: d.items.isEmpty
          ? _hint(widget.unreadOnly ? 'Keine ungelesenen Mails.' : 'Noch keine Mails abgerufen.')
          : Scrollbar(
              child: ListView.builder(
                padding: const EdgeInsets.only(bottom: 8),
                itemCount: d.items.length,
                itemBuilder: (_, i) {
                  final m = d.items[i];
                  final style = m.seen ? null : const TextStyle(fontWeight: FontWeight.bold);
                  return ListTile(
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    leading: Icon(m.seen ? Icons.drafts_outlined : Icons.mark_email_unread_outlined, size: 20, color: m.seen ? null : cs.primary),
                    title: Text(m.fromLabel, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
                    subtitle: Text(m.subject.isEmpty ? '(kein Betreff)' : m.subject, maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: Text(dashMailTime(m.date, now), style: const TextStyle(fontSize: 12)),
                    onTap: _open,
                  );
                },
              ),
            ),
    );
  }
}

Future<Map<String, dynamic>?> _mailSettings(BuildContext context, DashHost host, DashItem item) async {
  var anzahl = _int(item.settings, 'anzahl', 8);
  var ungelesen = item.settings['ungelesen'] == true;
  return showDialog<Map<String, dynamic>>(useRootNavigator: false, 
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: const Text('E-Mail-Widget'),
        content: SizedBox(
          width: 360,
          child: ListView(
            shrinkWrap: true,
            children: [
              const Text('Anzahl', style: TextStyle(fontWeight: FontWeight.bold)),
              for (final v in const [5, 8, 12, 20])
                ListTile(dense: true, leading: Icon(anzahl == v ? Icons.radio_button_checked : Icons.radio_button_unchecked), title: Text('$v Mails'), onTap: () => set(() => anzahl = v)),
              SwitchListTile(dense: true, title: const Text('Nur ungelesene'), value: ungelesen, onChanged: (v) => set(() => ungelesen = v)),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Abbrechen')),
          FilledButton(key: const Key('dash-set-ok'), onPressed: () => Navigator.pop(c, {'anzahl': anzahl, 'ungelesen': ungelesen}), child: const Text('OK')),
        ],
      ),
    ),
  );
}

// ================================================================== Wetter

const _wdShort = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];

/// Beschriftung eines Vorhersagetags: „Morgen“, danach Wochentag.
String dashWetterDayLabel(DateTime day, DateTime now) {
  final diff = dashDay(day).difference(dashDay(now)).inDays;
  if (diff == 0) return 'Heute';
  if (diff == 1) return 'Morgen';
  return _wdShort[day.weekday - 1];
}

Widget _wetter(BuildContext context, DashHost host, DashItem item, DashSize size) => DashWetterCard(key: ValueKey('wetter-${item.id}'), size: size);

class DashWetterCard extends StatefulWidget {
  const DashWetterCard({super.key, required this.size});

  final DashSize size;

  @override
  State<DashWetterCard> createState() => _DashWetterCardState();
}

class _DashWetterCardState extends State<DashWetterCard> {
  @override
  void initState() {
    super.initState();
    if (stows.weatherOn.value) unawaited(Weather.instance.refreshHome());
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([Weather.instance, stows.weatherOn]),
      builder: (context, _) {
        final w = Weather.instance;
        const icon = Icons.wb_sunny_outlined;
        final title = w.place.isEmpty ? 'Wetter' : w.place;
        if (!stows.weatherOn.value) {
          return DashCard(key: const Key('dash-wetter'), icon: icon, title: 'Wetter', child: _hint('Das Wetter ist in den Einstellungen ausgeschaltet.'));
        }
        final f = w.home;
        if (f == null) {
          return DashCard(
            key: const Key('dash-wetter'),
            icon: icon,
            title: title,
            child: w.loading
                ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                : _hint(w.lastError == null ? 'Noch kein Wetter. Standort erlauben und aktualisieren.' : 'Kein Wetter: ${w.lastError}'),
          );
        }
        final now = DateTime.now();
        final today = dashDay(now);
        final days = [for (var i = 1; i <= 3; i++) f.day(DateTime(today.year, today.month, today.day + i))].whereType<WxDay>().toList();
        final cur = f.now;
        final warn = currentHomeWarn();
        final theme = Theme.of(context);
        final small = widget.size.compact;
        if (widget.size.tiny) {
          // Die kleine Form zeigt so viele Tage, wie nebeneinander passen.
          final ahead = [for (var i = 1; i <= 7; i++) f.day(DateTime(today.year, today.month, today.day + i))].whereType<WxDay>().toList();
          return _tiny(context, theme, now, cur, ahead, f.day(today), warn == null ? '' : warnSymbols(warn));
        }
        final head = Row(
          children: [
            Text(cur.emoji, style: TextStyle(fontSize: small ? 30 : 52)),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(cur.tempText, style: small ? theme.textTheme.titleLarge : theme.textTheme.displaySmall),
                Text(WxIcons.label(cur.code), style: theme.textTheme.bodySmall),
                if (!small) Text('Regen heute bis ${cur.rain} %', style: theme.textTheme.bodySmall),
              ],
            ),
          ],
        );
        Widget dayCol(WxDay d) => Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(dashWetterDayLabel(d.day, now), style: theme.textTheme.labelLarge),
              Text(d.emoji, style: TextStyle(fontSize: small ? 22 : 34)),
              Text('${d.maxText} / ${d.minText}', style: theme.textTheme.bodySmall),
              if (!small)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.water_drop_outlined, size: 13, color: theme.colorScheme.primary),
                    Text('${d.rain}%', style: theme.textTheme.bodySmall),
                  ],
                ),
            ],
          ),
        );
        return GestureDetector(
          key: const Key('wetter-tap'),
          behavior: HitTestBehavior.translucent,
          onTap: () => showWeatherDetail(context),
          child: DashCard(
          key: const Key('dash-wetter'),
          icon: icon,
          title: title,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (warn != null) Text(warnSymbols(warn), key: const Key('wetter-warn'), style: const TextStyle(fontSize: 18)),
              IconButton(tooltip: 'Aktualisieren', visualDensity: VisualDensity.compact, icon: const Icon(Icons.refresh, size: 20), onPressed: w.loading ? null : () => w.refreshHome(force: true)),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: small
                ? Row(children: [Expanded(flex: 3, child: head), for (final d in days) dayCol(d)])
                : Column(
                    children: [
                      Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Align(alignment: Alignment.centerLeft, child: head)),
                      Expanded(child: Row(children: [for (final d in days) dayCol(d)])),
                      Text(Weather.attribution, style: theme.textTheme.labelSmall),
                    ],
                  ),
          ),
          ),
        );
      },
    );
  }

  /// Eine Zeile hoch (wie das Akku-Widget): heute und die nächsten Tage ganz klein, je breiter desto mehr
  /// (drei bis sieben); Antippen öffnet das große Fenster.
  Widget _tiny(BuildContext context, ThemeData theme, DateTime now, WxPoint cur, List<WxDay> days, WxDay? today, String warnText) {
    const tiny = TextStyle(fontSize: 10, height: 1.1);
    Widget cell(Widget child) => Expanded(child: FittedBox(fit: BoxFit.scaleDown, child: child));
    return Card(
      key: const Key('dash-wetter'),
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const Key('wetter-tap'),
        onTap: () => showWeatherDetail(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: LayoutBuilder(
            builder: (context, box) => Row(
            children: [
              // „Heute“ bekommt nur, was es braucht; der Rest gehört den Tagen.
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: box.maxWidth * 0.36),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(cur.emoji, style: const TextStyle(fontSize: 26)),
                      if (warnText.isNotEmpty) Text(warnText, key: const Key('wetter-warn'), style: const TextStyle(fontSize: 14)),
                      const SizedBox(width: 4),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(cur.tempText, style: theme.textTheme.titleMedium?.copyWith(height: 1.1)),
                          Text(today == null ? WxIcons.label(cur.code) : '${today.maxText} / ${today.minText}', style: tiny),
                          Text('💧 ${cur.rain}%', style: tiny),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              for (final d in days.take(dashTinyDays(box.maxWidth)))
                cell(
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(dashWetterDayLabel(d.day, now), style: tiny.copyWith(fontWeight: FontWeight.bold)),
                      Text(d.emoji, style: const TextStyle(fontSize: 18, height: 1.1)),
                      Text('${d.maxText}/${d.minText}', style: tiny),
                      Text('💧 ${d.rain}%', style: tiny),
                    ],
                  ),
                ),
            ],
          ),
          ),
        ),
      ),
    );
  }
}

/// Wie viele Vorhersagetage neben „Heute“ in [width] passen.
int dashTinyDays(double width) => ((width - 84) / 44).floor().clamp(3, 7);

// =================================================================== Wechsel

/// Widget-Typen, die das Wechsel-Widget zeigen kann (alle außer sich selbst).
List<DashWidgetType> rotatorChoices() => [for (final t in DashRegistry.all) if (t.id != DashTypes.wechsel && t.id != DashTypes.androidWidget) t];

/// Android-Widgets anderer Apps im Wechsel (Widget-ID und Name); Reihenfolge wie gespeichert.
List<({int id, String label})> rotatorAndroid(Map<String, dynamic> s) {
  final raw = s['android'];
  if (raw is! List) return const [];
  final out = <({int id, String label})>[];
  for (final e in raw) {
    if (e is! Map) continue;
    final id = e['id'];
    if (id is! num) continue;
    if (out.any((o) => o.id == id.toInt())) continue;
    out.add((id: id.toInt(), label: e['label'] is String ? e['label'] as String : 'Widget'));
  }
  return out;
}

/// Gewählte Typen in Reihenfolge der Registry; nur bekannte; ohne Auswahl: Anrufe und E-Mail
/// (außer es sind Android-Widgets gewählt).
List<String> rotatorTypes(Map<String, dynamic> s) {
  final sel = s['typen'];
  final ids = sel is List ? [for (final e in sel) if (e is String) e] : const <String>[];
  final known = [for (final t in rotatorChoices()) t.id];
  final out = [for (final id in known) if (ids.contains(id)) id];
  if (out.isNotEmpty || rotatorAndroid(s).isNotEmpty) return out;
  return [for (final id in [DashTypes.anrufe, DashTypes.mail]) if (known.contains(id)) id];
}

/// Alle Seiten des Wechsel-Widgets: erst die eigenen Typen, dann die Android-Widgets. Je Seite ein Schlüssel.
List<({String key, String? type, int? androidId, String label})> rotatorPages(Map<String, dynamic> s) => [
  for (final t in rotatorTypes(s)) (key: t, type: t, androidId: null, label: t),
  for (final a in rotatorAndroid(s)) (key: 'android:${a.id}', type: null, androidId: a.id, label: a.label),
];

/// Wechselzeit in Sekunden, auf 3 bis 600 begrenzt.
int rotatorSeconds(Map<String, dynamic> s) => _int(s, 'sek', 10).clamp(3, 600);

Widget _wechsel(BuildContext context, DashHost host, DashItem item, DashSize size) =>
    DashRotator(key: ValueKey('wechsel-${item.id}'), host: host, item: item, size: size);

class DashRotator extends StatefulWidget {
  const DashRotator({super.key, required this.host, required this.item, required this.size});

  final DashHost host;
  final DashItem item;
  final DashSize size;

  @override
  State<DashRotator> createState() => _DashRotatorState();
}

class _DashRotatorState extends State<DashRotator> {
  int _index = 0;
  Timer? _timer;
  DateTime _pausedUntil = DateTime.fromMillisecondsSinceEpoch(0);

  List<({String key, String? type, int? androidId, String label})> get _types => rotatorPages(widget.item.settings);

  @override
  void initState() {
    super.initState();
    _restart();
  }

  @override
  void didUpdateWidget(DashRotator old) {
    super.didUpdateWidget(old);
    if (rotatorSeconds(old.item.settings) != rotatorSeconds(widget.item.settings)) _restart();
  }

  void _restart() {
    _timer?.cancel();
    _timer = Timer.periodic(Duration(seconds: rotatorSeconds(widget.item.settings)), (_) => _tick());
  }

  void _tick() {
    if (!mounted || widget.host.editing) return;
    if (DateTime.now().isBefore(_pausedUntil)) return;
    final n = _types.length;
    if (n < 2) return;
    setState(() => _index = (_index + 1) % n);
  }

  /// Von Hand weiterschalten (Wischen): [step] = +1 nächstes, -1 vorheriges Widget.
  void _swipe(int step) {
    final n = _types.length;
    if (n < 2 || widget.host.editing) return;
    _pause();
    setState(() => _index = (_index + step + n) % n);
  }

  /// Berührung hält den Wechsel an (Zeit zum Lesen und Antippen).
  void _pause() => _pausedUntil = DateTime.now().add(const Duration(seconds: 30));

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final types = _types;
    final i = _index.clamp(0, types.length - 1);
    final cs = Theme.of(context).colorScheme;
    if (types.isEmpty) return const SizedBox.shrink();
    final page = types[i];
    final Widget content;
    if (page.androidId != null) {
      final child = DashItem(
        id: 'android-wechsel-${page.androidId}',
        type: DashTypes.androidWidget,
        x: 0,
        y: 0,
        w: widget.item.w,
        h: widget.item.h,
        settings: {androidWidgetIdKey: page.androidId, androidWidgetLabelKey: page.label},
      );
      content = AndroidWidgetTile(item: child, editing: widget.host.editing);
    } else {
      final type = DashRegistry.byId(page.type!);
      if (type == null) return const SizedBox.shrink();
      final child = DashItem(id: '${page.type}-wechsel', type: page.type!, x: 0, y: 0, w: widget.item.w, h: widget.item.h);
      content = type.builder(context, widget.host, child, widget.size);
    }
    return Listener(
      key: const Key('dash-rotator'),
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _pause(),
      child: GestureDetector(
        key: const Key('dash-rotator-swipe'),
        behavior: HitTestBehavior.translucent,
        // Wischen nach links = nächstes Widget, nach rechts = vorheriges.
        onHorizontalDragEnd: (d) {
          final v = d.primaryVelocity ?? 0;
          if (v < -250) {
            _swipe(1);
          } else if (v > 250) {
            _swipe(-1);
          }
        },
        child: Stack(
        children: [
          Positioned.fill(
            // Bei halber Höhe (eine Zeile) braucht ein gezeigtes Widget manchmal mehr Platz: dann abschneiden statt überlaufen.
            child: ClipRect(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 350),
                child: KeyedSubtree(key: ValueKey(page.key), child: content),
              ),
            ),
          ),
          if (types.length > 1)
            Positioned(
              right: 10,
              bottom: 4,
              child: IgnorePointer(
                child: Row(
                  children: [
                    for (var k = 0; k < types.length; k++)
                      Container(
                        width: 6,
                        height: 6,
                        margin: const EdgeInsets.only(left: 4),
                        decoration: BoxDecoration(shape: BoxShape.circle, color: k == i ? cs.primary : cs.outlineVariant),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
      ),
    );
  }
}

Future<Map<String, dynamic>?> _wechselSettings(BuildContext context, DashHost host, DashItem item) async {
  final sel = {...rotatorTypes(item.settings)};
  final android = [...rotatorAndroid(item.settings)];
  final removed = <int>[];
  final added = <int>[];
  var sek = rotatorSeconds(item.settings);
  return showDialog<Map<String, dynamic>>(useRootNavigator: false, 
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: const Text('Wechsel-Widget'),
        content: SizedBox(
          width: 380,
          child: ListView(
            shrinkWrap: true,
            children: [
              const Text('Wechselzeit', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                children: [
                  for (final v in const [5, 10, 15, 20, 30, 60])
                    ChoiceChip(label: Text('$v s'), selected: sek == v, onSelected: (_) => set(() => sek = v)),
                ],
              ),
              const SizedBox(height: 12),
              const Text('Widgets im Wechsel (mindestens eines)', style: TextStyle(fontWeight: FontWeight.bold)),
              for (final t in rotatorChoices())
                CheckboxListTile(
                  dense: true,
                  secondary: Icon(t.icon),
                  title: Text(t.name),
                  value: sel.contains(t.id),
                  onChanged: (v) => set(() => v == true ? sel.add(t.id) : sel.remove(t.id)),
                ),
              const SizedBox(height: 8),
              const Text('Android-Widgets anderer Apps', style: TextStyle(fontWeight: FontWeight.bold)),
              for (final a in android)
                ListTile(
                  key: Key('rotator-android-${a.id}'),
                  dense: true,
                  leading: const Icon(Icons.widgets_outlined),
                  title: Text(a.label),
                  trailing: IconButton(
                    tooltip: 'Entfernen',
                    icon: const Icon(Icons.close),
                    onPressed: () => set(() {
                      android.remove(a);
                      removed.add(a.id);
                    }),
                  ),
                ),
              TextButton.icon(
                key: const Key('rotator-android-add'),
                icon: const Icon(Icons.add),
                label: const Text('Android-Widget hinzufügen'),
                onPressed: () async {
                  final picked = await pickHostWidget(c);
                  if (picked == null) return;
                  set(() {
                    android.add((id: picked.id, label: picked.info.label));
                    added.add(picked.id);
                  });
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              // Beim Abbrechen die in diesem Dialog neu angelegten Widget-IDs wieder freigeben.
              for (final id in added) {
                unawaited(WidgetHostApi.release(id));
              }
              Navigator.pop(c);
            },
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            key: const Key('dash-set-ok'),
            onPressed: sel.isEmpty && android.isEmpty
                ? null
                : () {
                    for (final id in removed) {
                      if (!added.contains(id)) unawaited(WidgetHostApi.release(id));
                    }
                    Navigator.pop(c, {
                      'typen': sel.toList(),
                      'sek': sek,
                      'android': [for (final a in android) {'id': a.id, 'label': a.label}],
                    });
                  },
            child: const Text('OK'),
          ),
        ],
      ),
    ),
  );
}
