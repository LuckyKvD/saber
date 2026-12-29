import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/move/health_archive.dart';
import 'package:saber/components/ai_busy.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/move/health_coach.dart';
import 'package:saber/data/move/health_findings.dart';
import 'package:saber/data/move/health_records.dart';
import 'package:saber/data/move/health_report_pdf.dart';
import 'package:saber/data/move/health_summary.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/pages/move/health_ask.dart';
import 'package:saber/pages/move/report_share.dart';

/// Alle Berichte an einem Ort. [full] erstellt den Gesamtbericht (mit Rückfrage zur KI).
class HealthReportsCard extends StatelessWidget {
  const HealthReportsCard({super.key, required this.repo, required this.now, required this.full, required this.note});
  final MoveRepo repo;
  final DateTime now;
  final VoidCallback? full;
  final void Function(String) note;

  Future<void> _share(BuildContext context, String name, Future<Uint8List> Function(SummaryWriter? summary) build, {String? kind}) async {
    final n = await shareHealthPdf(context, '$name ${moveDateKey(now)}', build, kind: kind);
    if (n != null) note(n);
  }

  Future<void> _archive(BuildContext context) async {
    final years = HealthArchive.years(repo, await HealthFindings.list(), now).reversed.toList();
    if (!context.mounted) return;
    final year = years.length == 1
        ? years.single
        : await showDialog<int>(
            context: context,
            useRootNavigator: false,
            builder: (d) => SimpleDialog(
              title: const Text('Welches Jahr?'),
              children: [for (final y in years) SimpleDialogOption(onPressed: () => Navigator.pop(d, y), child: Text('$y'))],
            ),
          );
    if (year == null || !context.mounted) return;
    await _share(context, 'Gesundheitsakte $year', (_) async => HealthReportPdf.archive(repo, await HealthFindings.list(), year, now));
  }

  /// Nach Rückfrage fragt die KI; die Antwort wird gespeichert und als PDF angeboten.
  Future<void> _verdict(BuildContext context) async {
    if (!AiClient.configured) return note('Dafür muss die KI in den Einstellungen eingerichtet sein.');
    var busy = false;
    final text = await showDialog<String>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: false,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: const Text('Gesamtbeurteilung erstellen?'),
          content: busy
              ? const Column(mainAxisSize: MainAxisSize.min, children: [Text('Die KI liest alle Befunde. Das kann einige Minuten dauern.'), SizedBox(height: 12), AiBusy()])
              : Text('Alle Arztberichte, EKG-Einordnungen, Blutwerte und Messwerte gehen an ${AiClient.provider.label}.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Abbrechen')),
            FilledButton(
              key: const Key('verdict-create'),
              onPressed: busy
                  ? null
                  : () async {
                      set(() => busy = true);
                      try {
                        final result = await HealthCoach.verdict(repo, await HealthFindings.list(), now);
                        if (d.mounted) Navigator.pop(d, result);
                      } on Object {
                        note('Die KI hat nicht geantwortet.');
                        if (d.mounted) Navigator.pop(d);
                      }
                    },
              child: const Text('Erstellen'),
            ),
          ],
        ),
      ),
    );
    if (text == null || !context.mounted) return;
    await _share(context, 'Gesamtbeurteilung', (_) async => HealthReportPdf.verdict('Gesamtbeurteilung', text, now, repo: repo, findings: await HealthFindings.list()));
  }

  @override
  Widget build(BuildContext context) {
    Widget tile(String key, IconData icon, String title, String subtitle, VoidCallback? onTap) => ListTile(
      key: Key(key),
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.picture_as_pdf_outlined),
      enabled: onTap != null,
      onTap: onTap,
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            tile('health-export', Icons.summarize_outlined, 'Gesamtbericht', 'Alles auf einen Blick, mit Einschätzung der KI', full),
            tile('report-archive', Icons.folder_shared_outlined, 'Gesundheitsakte weitergeben', 'Ein Jahr mit allen Werten und Befunden als PDF', () => unawaited(_archive(context))),
            tile('report-verdict', Icons.hub_outlined, 'Gesamtbeurteilung (1–2 Seiten)', 'Alle Befunde verknüpft, mit Fragen an den Arzt', () => unawaited(_verdict(context))),
            tile('report-lab', Icons.bloodtype_outlined, 'Blutbericht', 'Alle Werte im Vergleich, jeder erklärt', () => _share(context, 'Blutbericht', (ai) async => HealthReportPdf.lab(await HealthFindings.list(), now, repo: repo, summary: ai), kind: 'lab')),
            tile('report-ekg', Icons.monitor_heart_outlined, 'EKG-Bericht', 'Alle EKGs mit Erklärung der Begriffe', () => _share(context, 'EKG-Bericht', (ai) async => HealthReportPdf.ekg(await HealthFindings.list(), now, originals: HealthFindings.pdf, summary: ai), kind: 'ekg')),
            tile(
              'report-vaccines',
              Icons.vaccines_outlined,
              'Impfbericht',
              '${HealthRecords.of(repo.state, RecordKind.vaccine).length} Impfungen aus deiner Akte',
              () => _share(context, 'Impfbericht', (_) => HealthReportPdf.vaccines(repo, now)),
            ),
            ListTile(
              key: const Key('report-ask'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.question_answer_outlined),
              title: const Text('Fragen zu deinen Berichten'),
              subtitle: const Text('Die KI antwortet, gespeichert wird nichts'),
              onTap: () => showHealthAsk(context, 'Fragen zu deinen Berichten', () async => HealthCoach.overall(repo, await HealthFindings.list(), now).join('\n')),
            ),
            const Text('Einzelberichte: unter „Befunde“ auf ein Blutblatt, EKG oder einen Arztbericht tippen, dann „Als PDF“.'),
          ],
        ),
      ),
    );
  }
}
