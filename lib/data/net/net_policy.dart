import 'package:feder_net/feder_net.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/net/net_blocked.dart';
import 'package:saber/data/net/net_countries.dart';
import 'package:saber/data/net_status.dart';
import 'package:saber/data/prefs.dart';

/// Warum eine Übertragung gerade wartet.
enum NetWait {
  /// Datensparmodus oder große Datei im Mobilfunk.
  wifi('wartet auf WLAN'),

  /// Hintergrund-Schalter für Mobilfunk oder Roaming aus.
  allowedNet('wartet auf erlaubtes Netz'),

  /// Roaming in einem Land außerhalb der Länderliste (oder Land unbekannt).
  roamingOutside('wartet: Roaming außerhalb EU/EWR');

  const NetWait(this.label);
  final String label;
}

/// Ergebnis der Prüfung: [wait] ist `null`, wenn übertragen werden darf.
class NetDecision {
  const NetDecision(this.wait);
  static const ok = NetDecision(null);
  final NetWait? wait;
  bool get allowed => wait == null;
}

/// Alle Einstellungen und Messwerte, die in die Entscheidung eingehen (rein, gut testbar).
class NetInput {
  const NetInput({
    required this.kind,
    this.metered = false,
    this.country = '',
    this.roamingEuOnly = true,
    this.countries = const {},
    this.dataSaver = false,
    this.syncMobile = false,
    this.syncRoaming = false,
    this.bigLimitBytes = 50 * 1024 * 1024,
  });

  /// `wifi`, `cell`, `roaming`, `other`, `none`, `unknown`.
  final String kind;
  final bool metered;
  final String country;
  final bool roamingEuOnly;
  final Set<String> countries;
  final bool dataSaver;
  final bool syncMobile;
  final bool syncRoaming;
  final int bigLimitBytes;
}

/// Die zentrale Prüfstelle für jede Übertragung. Eine Entscheidung gilt immer für den Augenblick der Frage;
/// bei Netz- oder Länderwechsel wird neu gefragt.
abstract class NetPolicy {
  const NetPolicy._();

  /// Reine Entscheidung. [bytes] `null` = Größe unbekannt, gilt als groß.
  /// [background]: Läufe ohne Nutzer (WorkManager, Warteschlange); sie fragen nie nach.
  /// [allowOnce]: der Nutzer hat genau diese Übertragung freigegeben.
  /// [released]: zeitlich begrenzte Freigabe außerhalb der Länderliste.
  static NetDecision decide(
    NetInput i, {
    int? bytes,
    required bool background,
    bool allowOnce = false,
    bool released = false,
  }) {
    if (i.kind == 'none' || i.kind == 'unknown' || i.kind == 'other') return NetDecision.ok;
    // Getaktetes WLAN (Hotspot) zählt wie Mobilfunk, aber nie als Roaming.
    final cellLike = i.kind == 'cell' || i.kind == 'roaming' || (i.kind == 'wifi' && i.metered);
    if (!cellLike) return NetDecision.ok;
    final roaming = i.kind == 'roaming';

    if (roaming && i.roamingEuOnly && !i.countries.contains(i.country.toLowerCase())) {
      // Gilt auch dann, wenn Roaming erlaubt ist: außerhalb der Liste nur mit ausdrücklicher Freigabe.
      if (!allowOnce && !released) return const NetDecision(NetWait.roamingOutside);
      return NetDecision.ok;
    }
    if (allowOnce) return NetDecision.ok;

    if (background) {
      if (!i.syncMobile) return const NetDecision(NetWait.allowedNet);
      if (roaming && !i.syncRoaming) return const NetDecision(NetWait.allowedNet);
    }
    if (i.dataSaver && (bytes == null || bytes >= i.bigLimitBytes)) return const NetDecision(NetWait.wifi);
    return NetDecision.ok;
  }

  // ---- Zustand --------------------------------------------------------------------------------

  /// Für Tests austauschbar.
  static DateTime Function() clock = DateTime.now;

  static DateTime? _releasedUntil;
  static final Set<String> _once = {};

  /// Zählt hoch, wenn sich Freigaben ändern.
  static final changed = ValueNotifier<int>(0);

  static bool get released => _releasedUntil != null && clock().isBefore(_releasedUntil!);

  /// Zeitlich begrenzte Freigabe außerhalb der Länderliste (für den Vordergrund).
  static void releaseFor(Duration d) {
    _releasedUntil = clock().add(d);
    changed.value++;
  }

  static void allowOnce(String jobId) {
    _once.add(jobId);
    changed.value++;
  }

  /// Auftrag, der gerade läuft; [guard] berücksichtigt dafür „Einmal jetzt erlauben“.
  static String? activeJob;

  static bool isAllowedOnce(String jobId) => _once.contains(jobId);

  static void finished(String jobId) => _once.remove(jobId);

  static void reset() {
    _releasedUntil = null;
    _once.clear();
    _simulated = null;
    changed.value++;
  }

  // ---- Testbetrieb „Netz simulieren“ ------------------------------------------------------------

  static NetInfo? _simulated;
  static DateTime? _simulatedAt;
  static const simulationMax = Duration(minutes: 30);

  /// Das Netz wird gerade nur vorgetäuscht (Testseite).
  static final simulating = ValueNotifier<bool>(false);

  /// Setzt Werte, die die Prüfung statt der echten sieht. Rührt das Netz selbst nicht an.
  static void simulate(NetInfo? info) {
    _simulated = info;
    _simulatedAt = info == null ? null : clock();
    simulating.value = info != null;
    changed.value++;
  }

  /// Läuft die Simulation noch? Nach [simulationMax] schaltet sie sich selbst ab.
  static NetInfo? get simulated {
    final s = _simulated;
    if (s == null) return null;
    if (clock().difference(_simulatedAt!) > simulationMax) {
      simulate(null);
      return null;
    }
    return s;
  }

  // ---- Prüfung im Vordergrund -------------------------------------------------------------------

  /// Was die Prüfung gerade sieht: Messwerte des Systems oder die vorgetäuschten Werte.
  static (String, bool, String) observed() {
    final sim = simulated;
    return (sim?.type ?? NetStatus.kind.value, sim?.metered ?? NetStatus.metered.value, sim?.country ?? NetStatus.country.value);
  }

  /// Aktuelle Eingaben aus NetStatus und Einstellungen. Liest die Einstellungen erst, wenn es nötig ist.
  static NetInput current() {
    final (kind, metered, country) = observed();
    if (kind != 'cell' && kind != 'roaming' && !(kind == 'wifi' && metered)) return NetInput(kind: kind, metered: metered, country: country);
    return NetInput(
      kind: kind,
      metered: metered,
      country: country,
      roamingEuOnly: stows.roamingEuOnly.value,
      countries: NetCountries.parse(stows.roamingCountries.value),
      dataSaver: stows.dataSaver.value && !saverPaused(),
      syncMobile: stows.syncMobileData.value,
      syncRoaming: stows.syncRoaming.value,
      bigLimitBytes: stows.bigFileLimitMb.value * 1024 * 1024,
    );
  }

  /// Verknüpfung zur einstündigen Aussetzung des Datensparmodus (setzt [DataSaver]).
  static bool Function() saverPaused = () => false;

  /// Liefert den Kontext für die Nachfrage (setzt main.dart auf den Wurzel-Navigator).
  static BuildContext? Function() askContext = () => null;

  /// Die eine Frage, die jede Übertragung stellt: „darfJetztÜbertragen“.
  static NetDecision darfJetztUebertragen({int? bytes, required bool background, String? jobId}) {
    final i = current();
    return decide(i, bytes: bytes, background: background, allowOnce: jobId != null && isAllowedOnce(jobId), released: released);
  }

  static String _where() {
    final c = observed().$3;
    return c.isEmpty ? 'Land unbekannt' : NetCountries.name(c);
  }

  /// Hinweistext für die Oberfläche; `null`, wenn erlaubt.
  static String? message(NetDecision d, String what) => switch (d.wait) {
    null => null,
    NetWait.wifi => '$what wartet auf WLAN (Datensparmodus oder große Datei).',
    NetWait.allowedNet => '$what wartet auf ein erlaubtes Netz (Hintergrund-Schalter in den Netz-Einstellungen).',
    NetWait.roamingOutside => '$what wartet: Roaming außerhalb der Länderliste (${_where()}).',
  };

  /// Für Aktionen des Nutzers: erlaubt → `null`. Außerhalb der Länderliste fragt Feder nach und gibt
  /// bei „Freigeben“ 15 Minuten lang frei. Sonst kommt der Hinweistext zurück.
  static Future<String?> gate(String what, {int? bytes, String? jobId}) async {
    var d = darfJetztUebertragen(bytes: bytes, background: false, jobId: jobId);
    if (d.wait == NetWait.roamingOutside) {
      final ctx = askContext();
      if (ctx != null && ctx.mounted) {
        final ok = await showDialog<bool>(
          context: ctx,
          builder: (c) => AlertDialog(
            title: const Text('Roaming außerhalb der Länderliste'),
            content: Text(
              'Du bist in ${observed().$3.isEmpty ? 'einem unbekannten Land' : NetCountries.name(observed().$3)}. '
              'Dort kann Datenverkehr teuer werden. Soll Feder für 15 Minuten trotzdem übertragen?',
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Nein')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Für 15 Minuten freigeben')),
            ],
          ),
        );
        if (ok == true) {
          releaseFor(const Duration(minutes: 15));
          d = darfJetztUebertragen(bytes: bytes, background: false, jobId: jobId);
        }
      }
    }
    return message(d, what);
  }

  /// Stille Prüfung für automatische Läufe im Vordergrund (Mail, Sync): fragt nicht nach, wirft bei Sperre.
  static void guard(String what, {int? bytes, String? jobId}) {
    final m = message(darfJetztUebertragen(bytes: bytes ?? 0, background: false, jobId: jobId ?? activeJob), what);
    if (m != null) throw NetBlockedException(m);
  }

  /// Wie [gate], wirft aber [NetBlockedException].
  static Future<void> require(String what, {int? bytes}) async {
    final m = await gate(what, bytes: bytes);
    if (m != null) throw NetBlockedException(m);
  }

  // ---- Prüfung im Hintergrund -------------------------------------------------------------------

  /// Für WorkManager-Läufe: liest Netzauskunft und Einstellungen selbst. Fragt nie nach.
  static Future<bool> backgroundOk({int? bytes}) async {
    try {
      final info = await FederNet.info();
      if (info == null) return true;
      if (info.type != 'cell' && info.type != 'roaming' && !(info.type == 'wifi' && info.metered)) return true;
      await Future.wait([
        stows.roamingEuOnly.waitUntilRead(),
        stows.roamingCountries.waitUntilRead(),
        stows.dataSaver.waitUntilRead(),
        stows.syncMobileData.waitUntilRead(),
        stows.syncRoaming.waitUntilRead(),
        stows.bigFileLimitMb.waitUntilRead(),
      ]);
      final i = NetInput(
        kind: info.type,
        metered: info.metered,
        country: info.country,
        roamingEuOnly: stows.roamingEuOnly.value,
        countries: NetCountries.parse(stows.roamingCountries.value),
        dataSaver: stows.dataSaver.value,
        syncMobile: stows.syncMobileData.value,
        syncRoaming: stows.syncRoaming.value,
        bigLimitBytes: stows.bigFileLimitMb.value * 1024 * 1024,
      );
      return decide(i, bytes: bytes ?? 0, background: true).allowed;
    } on Object {
      return true; // lieber versuchen als fälschlich sperren (wie bei NetStatus)
    }
  }
}

/// Eine Übertragung, die wegen der Netzprüfung wartet (Anzeige unter „Wartende Aufgaben“).
class NetJob {
  NetJob({required this.id, required this.title, required this.wait, required this.retry});
  final String id;
  final String title;
  final NetWait? wait;

  /// Startet die Übertragung erneut (wird nach „Einmal jetzt erlauben“ und bei Netzwechsel aufgerufen).
  final Future<void> Function() retry;
}

abstract class NetJobs {
  const NetJobs._();

  static final list = ValueNotifier<List<NetJob>>(const []);

  static void add(NetJob j) => list.value = [...list.value.where((x) => x.id != j.id), j];

  static void remove(String id) => list.value = [...list.value.where((x) => x.id != id)];

  /// „Einmal jetzt erlauben“: gilt nur für diese eine Übertragung.
  static Future<void> allowOnce(String id) async {
    final j = list.value.where((x) => x.id == id).firstOrNull;
    if (j == null) return;
    NetPolicy.allowOnce(id);
    remove(id);
    await j.retry();
  }

  /// Nach Netz- oder Länderwechsel: alles erneut versuchen, was jetzt erlaubt ist.
  static Future<void> retryAllowed() async {
    for (final j in [...list.value]) {
      if (NetPolicy.darfJetztUebertragen(bytes: null, background: false, jobId: j.id).allowed) {
        remove(j.id);
        await j.retry();
      }
    }
  }
}
