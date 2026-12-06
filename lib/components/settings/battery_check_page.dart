import 'package:material_ui/material_ui.dart';
import 'package:saber/data/battery_check.dart';
import 'package:saber/data/notify/notice_platform.dart';
import 'package:saber/data/notify/notices.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/sync_options.dart';

/// Feder Akku-Check: Was Feder im Hintergrund tut, wie Android die App behandelt und wo der
/// tatsächliche Verbrauch steht. Eine App kann ihren eigenen Akkuverbrauch nicht auslesen.
class BatteryCheckPage extends StatefulWidget {
  const BatteryCheckPage({super.key});

  @override
  State<BatteryCheckPage> createState() => _BatteryCheckPageState();
}

class _BatteryCheckPageState extends State<BatteryCheckPage> {
  BatteryStatus? _status;
  bool? _notices;
  bool? _exact;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final st = await BatteryCheck.status();
      final n = Notices.instance;
      await n.init();
      final enabled = await n.platform.enabled();
      final exact = await n.platform.canScheduleExact();
      if (mounted) {
        setState(() {
          _status = st;
          _notices = enabled;
          _exact = exact;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Widget _intervalTile(Key key, String title, int value, void Function(int) set) {
    final options = {...SyncOptions.intervals, value}.toList()..sort();
    return ListTile(
      leading: const Icon(Icons.timer_outlined),
      title: Text(title),
      trailing: DropdownButton<int>(
        key: key,
        value: value,
        items: [for (final m in options) DropdownMenuItem(value: m, child: Text(SyncOptions.label(m)))],
        onChanged: (v) {
          if (v == null) return;
          set(v);
          setState(() {});
        },
      ),
    );
  }

  Widget _row(IconData icon, String title, String sub, {Color? color}) => ListTile(
    leading: Icon(icon, color: color),
    title: Text(title),
    subtitle: Text(sub),
  );

  @override
  Widget build(BuildContext context) {
    final st = _status;
    final scheme = Theme.of(context).colorScheme;
    final bgOn = stows.noticeEvents.value || stows.noticeTasks.value || stows.noticeNews.value;
    return Scaffold(
      appBar: AppBar(title: const Text('Akku-Check')),
      body: ListView(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Text(
              'Fakt: Eine App kann ihren eigenen Akkuverbrauch nicht auslesen. Den echten Wert zeigt nur Android '
              '(Knopf unten). Hier steht, was Feder im Hintergrund tut und wie Android Feder behandelt.',
            ),
          ),
          if (_error != null) Padding(padding: const EdgeInsets.all(16), child: Text(_error!, style: TextStyle(color: scheme.error))),
          const Padding(padding: EdgeInsets.fromLTRB(16, 8, 16, 0), child: Text('Was Feder im Hintergrund tut', style: TextStyle(fontWeight: FontWeight.bold))),
          _row(
            Icons.sync,
            bgOn ? 'Prüfung für Meldungen: alle ${SyncOptions.label(stows.noticeIntervalMin.value).toLowerCase()}' : 'Prüfung für Meldungen: aus',
            bgOn
                ? 'Jede Prüfung startet Feder kurz im Hintergrund und fragt Nextcloud ab (Termine, Aufgaben, News). Das ist der größte Akku-Posten.'
                : 'Meldungen für Termine, Aufgaben und News sind aus; es läuft keine regelmäßige Prüfung.',
          ),
          if (bgOn)
            _intervalTile(
              const Key('battery-interval'),
              'Meldungen prüfen alle',
              stows.noticeIntervalMin.value,
              (v) => stows.noticeIntervalMin.value = v,
            ),
          if (bgOn)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Text(
                'Vermutung: Seltener prüfen spart Akku. Meldungen zu schon bekannten Terminen kommen weiter pünktlich (Android-Wecker); neue Termine anderer Geräte werden dann später bemerkt.',
                style: TextStyle(fontSize: 12),
              ),
            ),
          _row(
            Icons.cloud_sync_outlined,
            stows.syncInBackground.value ? 'Notiz-Sync im Hintergrund: an (${SyncOptions.label(stows.syncIntervalMin.value).toLowerCase()})' : 'Notiz-Sync im Hintergrund: aus',
            'Läuft nur, wenn der Akku nicht schwach ist; beim Tagesintervall zusätzlich nur bei untätigem Gerät.',
          ),
          if (stows.syncInBackground.value)
            _intervalTile(
              const Key('sync-interval'),
              'Notiz-Sync alle',
              stows.syncIntervalMin.value,
              (v) => stows.syncIntervalMin.value = v,
            ),
          _row(
            Icons.alarm,
            'Erinnerungen',
            'Termin-, Aufgaben-, Notiz- und Weiterschauen-Meldungen sind Android-Wecker. Sie verbrauchen praktisch nichts, solange Android sie nicht verzögert.',
          ),
          _row(
            Icons.phone_android,
            'Wenn Feder geöffnet ist',
            'Die Sync-Anzeige in der Leiste prüft alle 2 Sekunden den Übertragungsstand, der Film-Player speichert alle 5 Sekunden die Position. Beides nur bei geöffneter App.',
          ),
          SwitchListTile(
            key: const Key('sync-mobile'),
            secondary: const Icon(Icons.signal_cellular_alt),
            title: const Text('Mobile Daten für Hintergrundläufe'),
            subtitle: const Text('Aus: Hintergrund-Sync und Meldungsprüfung laufen nur ohne Datenvolumen-Begrenzung (WLAN).'),
            value: stows.syncMobileData.value,
            onChanged: (v) => setState(() => stows.syncMobileData.value = v),
          ),
          SwitchListTile(
            key: const Key('sync-roaming'),
            secondary: const Icon(Icons.public),
            title: const Text('Auch im Roaming'),
            subtitle: const Text('Nur wirksam, wenn mobile Daten erlaubt sind.'),
            value: stows.syncRoaming.value,
            onChanged: stows.syncMobileData.value ? (v) => setState(() => stows.syncRoaming.value = v) : null,
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'Fakt: Android erlaubt Hintergrundläufe frühestens alle 15 Minuten. „5 Min.“ gilt deshalb nur bei geöffneter Feder (Meldungen); im Hintergrund wird daraus 15 Min. Die Schalter wirken nur auf Hintergrundläufe, nicht auf das, was du in der geöffneten App auslöst.',
              style: TextStyle(fontSize: 12),
            ),
          ),
          const Divider(),
          const Padding(padding: EdgeInsets.fromLTRB(16, 8, 16, 0), child: Text('Wie Android Feder behandelt', style: TextStyle(fontWeight: FontWeight.bold))),
          if (st == null && _error == null) const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator()),
          if (st != null) ...[
            _row(
              st.ignoring ? Icons.check_circle_outline : Icons.warning_amber_rounded,
              st.ignoring ? 'Akku-Optimierung: Feder ist ausgenommen' : 'Akku-Optimierung: Feder wird optimiert',
              st.ignoring
                  ? 'Android lässt Feder im Hintergrund in Ruhe. Das kostet etwas mehr Akku, Meldungen kommen zuverlässiger.'
                  : 'Android darf Hintergrundarbeit und Wecker von Feder verzögern. Spart Akku, kann Meldungen verspäten. Bei verspäteten Meldungen: ausnehmen.',
              color: st.ignoring ? null : scheme.tertiary,
            ),
            _row(
              st.restricted ? Icons.block : Icons.check_circle_outline,
              st.restricted ? 'Hintergrund: eingeschränkt' : 'Hintergrund: nicht eingeschränkt',
              st.restricted ? 'Android blockiert Hintergrundarbeit von Feder. Meldungen können ausbleiben.' : 'Keine ausdrückliche Einschränkung.',
              color: st.restricted ? scheme.error : null,
            ),
            _row(Icons.layers_outlined, 'Standby-Gruppe: ${st.bucketName}', 'Je seltener du Feder nutzt, desto stärker bremst Android die Hintergrundarbeit.'),
            _row(Icons.battery_saver, st.powerSave ? 'Energiesparmodus: an' : 'Energiesparmodus: aus', st.powerSave ? 'Im Energiesparmodus laufen Hintergrundprüfungen kaum.' : 'Kein Einfluss gerade.'),
          ],
          if (_notices != null)
            _row(
              _notices! ? Icons.notifications_active_outlined : Icons.notifications_off_outlined,
              _notices! ? 'Meldungen: erlaubt' : 'Meldungen: von Android blockiert',
              _notices! ? 'Android lässt Feder Meldungen anzeigen.' : 'Ohne Erlaubnis kommt keine Erinnerung an. In den App-Einstellungen unter Benachrichtigungen erlauben.',
              color: _notices! ? null : scheme.error,
            ),
          if (_exact != null)
            _row(
              _exact! ? Icons.alarm_on : Icons.alarm_off,
              _exact! ? 'Exakte Wecker: erlaubt' : 'Exakte Wecker: nicht erlaubt',
              _exact! ? 'Erinnerungen kommen auf die Minute.' : 'Erinnerungen können ungenau kommen (Android-Einstellung „Wecker und Erinnerungen“).',
              color: _exact! ? null : scheme.tertiary,
            ),
          const Divider(),
          ListTile(
            key: const Key('battery-usage'),
            leading: const Icon(Icons.battery_full),
            title: const Text('Akkuverbrauch in Android ansehen'),
            subtitle: const Text('Zeigt, wie viel Akku Feder wirklich braucht.'),
            onTap: () => BatteryCheck.openUsage().catchError((_) {}),
          ),
          ListTile(
            leading: const Icon(Icons.tune),
            title: const Text('Akku-Optimierung für Feder ändern'),
            onTap: () => BatteryCheck.openOptimization().catchError((_) {}),
          ),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('App-Einstellungen von Feder (Android)'),
            onTap: () => BatteryCheck.openAppDetails().catchError((_) {}),
          ),
          ListTile(leading: const Icon(Icons.refresh), title: const Text('Neu prüfen'), onTap: _load),
        ],
      ),
    );
  }
}
