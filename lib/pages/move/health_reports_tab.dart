import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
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
