import 'package:material_ui/material_ui.dart';
import 'package:saber/data/net_errors.dart';
import 'package:saber/data/offline/offline_queue.dart';
import 'package:saber/pages/jobs_page.dart';

/// Zeigt, was noch auf die Übertragung wartet, und abgelehnte Änderungen mit „Erneut“ und „Verwerfen“.
/// Ist nichts vorgemerkt, nimmt der Streifen keinen Platz ein.
class OfflineBanner extends StatefulWidget {
  const OfflineBanner({super.key, required this.prefix, this.onChanged});

  /// Welche Art Änderungen: `task.`, `contact.`, `mail.`.
  final String prefix;

  /// Wird aufgerufen, wenn sich durch „Jetzt übertragen“ oder „Verwerfen“ etwas geändert hat (Liste neu laden).
  final VoidCallback? onChanged;

  /// Eine Zeile zum Lesen für eine Änderung.
  static String describe(OfflineOp o) {
    final label = (o.data['label'] as String?)?.trim();
    final name = (label == null || label.isEmpty) ? '' : ': $label';
    return switch (o.kind) {
      'task.update' when o.data['done'] == 1 => 'Erledigt$name',
      'task.update' when o.data['reopen'] == 1 => 'Wieder offen$name',
      'task.update' => 'Geändert$name',
      'task.save' => 'Gespeichert$name',
      'task.add' => 'Neu$name',
      'task.delete' => 'Gelöscht$name',
      'contact.create' => 'Neuer Kontakt$name',
      'contact.update' => 'Kontakt geändert$name',
      'contact.delete' => 'Kontakt gelöscht$name',
      'mail.flags' => 'Mail markiert$name',
      'mail.move' => 'Mail verschoben$name',
      'mail.delete' => 'Mail gelöscht$name',
      _ => 'Änderung$name',
    };
  }

  @override
  State<OfflineBanner> createState() => _OfflineBannerState();
}

class _OfflineBannerState extends State<OfflineBanner> {
  List<OfflineOp> _ops = const [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    OfflineQueue.instance.changed.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    OfflineQueue.instance.changed.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final l = await OfflineQueue.instance.ops(prefix: widget.prefix);
      if (mounted) setState(() => _ops = l);
    } on Object {
      // gesperrt oder Speicherfehler: kein Streifen
    }
  }

  Future<void> _flush() async {
    setState(() => _busy = true);
    NetErrors.markOnline(); // ausdrücklicher Wunsch: jetzt versuchen, auch wenn Feder das Netz gerade für weg hält
    try {
      await OfflineQueue.instance.flush(prefix: widget.prefix);
      widget.onChanged?.call();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_ops.isEmpty) return const SizedBox.shrink();
    final waiting = _ops.where((o) => !o.rejected).length;
    final rejected = _ops.where((o) => o.rejected).toList();
    final scheme = Theme.of(context).colorScheme;
    return Container(
      key: const Key('offline-banner'),
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (waiting > 0)
            Row(
              children: [
                const Icon(Icons.cloud_off_outlined, size: 18),
                const SizedBox(width: 8),
                Expanded(child: Text(waiting == 1 ? '1 Änderung wartet auf die Übertragung.' : '$waiting Änderungen warten auf die Übertragung.', key: const Key('offline-waiting'))),
                TextButton(key: const Key('offline-flush'), onPressed: _busy ? null : _flush, child: const Text('Jetzt übertragen')),
                IconButton(key: const Key('offline-jobs'), tooltip: 'Alle wartenden Aufgaben', visualDensity: VisualDensity.compact, icon: const Icon(Icons.list_alt_outlined), onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const JobsPage()))),
              ],
            ),
          for (final o in rejected)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                key: Key('offline-rejected-${o.id}'),
                children: [
                  Icon(Icons.error_outline, size: 18, color: scheme.error),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('Abgelehnt – ${OfflineBanner.describe(o)}\n${o.error ?? ''}', maxLines: 3, overflow: TextOverflow.ellipsis),
                  ),
                  TextButton(
                    onPressed: () async {
                      await OfflineQueue.instance.retry(o.id);
                      await _flush();
                    },
                    child: const Text('Erneut'),
                  ),
                  TextButton(
                    onPressed: () async {
                      await OfflineQueue.instance.discard(o.id);
                      widget.onChanged?.call();
                    },
                    child: const Text('Verwerfen'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
