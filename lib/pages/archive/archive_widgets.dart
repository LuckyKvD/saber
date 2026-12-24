import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/security/app_lock.dart';
import 'package:saber/data/ablage/ablage_backend.dart';
import 'package:saber/data/archive/archive_keys.dart';
import 'package:saber/data/archive/archive_session.dart';
import 'package:saber/data/archive/archive_vault.dart';
import 'package:saber/data/crypto/feder_crypto.dart';
import 'package:saber/data/prefs.dart';

const _secureChannel = MethodChannel('de.luckykvd.feder/secure');
var _secureHolds = 0;

/// Sperrt Bildschirmfotos und App-Vorschau, solange mindestens eine Stelle
/// Archiv-Inhalte zeigt.
Future<void> holdSecure(bool on) async {
  _secureHolds += on ? 1 : -1;
  if (_secureHolds < 0) _secureHolds = 0;
  try {
    final wanted = _secureHolds > 0 || AppLock.secureWanted(lock: stows.appLockEnabled.value, allowScreenshots: stows.allowScreenshots.value);
    await _secureChannel.invokeMethod<void>('setSecure', wanted);
  } on Object {
    // Tests
  }
}

/// Für Seiten über dem Archiv: ohne Bildschirmfoto, und beim Sperren zu.
mixin ClosesOnArchiveLock<T extends StatefulWidget> on State<T> {
  ArchiveSession get archiveSession;

  @override
  void initState() {
    super.initState();
    archiveSession.addListener(_closeIfLocked);
    holdSecure(true);
  }

  @override
  void dispose() {
    archiveSession.removeListener(_closeIfLocked);
    holdSecure(false);
    super.dispose();
  }

  void _closeIfLocked() {
    if (!mounted || archiveSession.unlocked) return;
    final route = ModalRoute.of(context);
    if (route != null && route.isActive) Navigator.of(context).removeRoute(route);
  }
}

/// Entsperren mit Fingerabdruck und PIN. `false` bei Abbruch.
/// Wirft [ArchiveLocked], [KeystoreCancelled] oder [KeystoreInvalidated].
Future<bool> unlockArchive(BuildContext context, ArchiveSession s) async {
  if (s.unlocked) return true;
  final wrapped = await s.external(s.vault.openWithFingerprint);
  String? error;
  while (context.mounted) {
    final pin = await askPin(context, error: error);
    if (pin == null) return false;
    try {
      await s.unlock(await s.vault.openWithPin(wrapped, pin));
      return true;
    } on ArchiveLocked catch (e) {
      error = e.message;
      final c = s.vault.config!.throttle;
      if (c.exhausted || c.waitSeconds(DateTime.now().millisecondsSinceEpoch) > 0) rethrow;
    }
  }
  return false;
}

/// Eingabefeld für die 6-stellige Archiv-PIN.
class PinField extends StatelessWidget {
  const PinField({super.key, required this.controller, required this.label, this.autofocus = false, this.onSubmitted});
  final TextEditingController controller;
  final String label;
  final bool autofocus;
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    autofocus: autofocus,
    obscureText: true,
    enableSuggestions: false,
    autocorrect: false,
    enableIMEPersonalizedLearning: false,
    keyboardType: TextInputType.number,
    maxLength: ArchiveKeys.pinLength,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    decoration: InputDecoration(labelText: label, counterText: ''),
    onSubmitted: (_) => onSubmitted?.call(),
  );
}

/// Fragt die PIN ab; `null` bei Abbruch.
Future<String?> askPin(BuildContext context, {String title = 'Archiv-PIN', String? error}) {
  final c = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (error != null) Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          PinField(key: const Key('archive-pin'), controller: c, label: 'PIN (6 Ziffern)', autofocus: true, onSubmitted: () => Navigator.pop(context, c.text)),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
        FilledButton(key: const Key('archive-pin-ok'), onPressed: () => Navigator.pop(context, c.text), child: const Text('Weiter')),
      ],
    ),
  );
}

/// Neue PIN zweimal eingeben, mit Prüfung auf leicht erratbare; `null` bei Abbruch.
Future<String?> askNewPin(BuildContext context) {
  final a = TextEditingController();
  final b = TextEditingController();
  String? error;
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (context) => StatefulBuilder(
      builder: (context, set) {
        void done() {
          final problem = ArchiveKeys.pinProblem(a.text) ?? (a.text == b.text ? null : 'Die beiden Eingaben sind verschieden.');
          if (problem != null) {
            set(() => error = problem);
          } else {
            Navigator.pop(context, a.text);
          }
        }

        return AlertDialog(
          title: const Text('Neue Archiv-PIN'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Sechs Ziffern, nur für das Archiv. Keine Reihen, keine Daten.'),
                PinField(key: const Key('archive-pin-new'), controller: a, label: 'Neue PIN', autofocus: true),
                PinField(key: const Key('archive-pin-again'), controller: b, label: 'Noch einmal', onSubmitted: done),
                if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
            FilledButton(key: const Key('archive-pin-new-ok'), onPressed: done, child: const Text('Weiter')),
          ],
        );
      },
    ),
  );
}

/// Zeigt einen neuen Wiederherstellungsschlüssel und fragt zwei Blöcke zurück.
/// Gibt die Schlüsselbytes erst nach richtiger Antwort zurück.
Future<Uint8List?> confirmRecoveryKey(BuildContext context, {Uint8List? bytes, List<int>? ask}) async {
  final raw = bytes ?? ArchiveKeys.randomBytes(32);
  final text = FederCrypto.encodeRecoveryKey(raw);
  final blocks = FederCrypto.recoveryKeyBlocks(text);
  final indices = ask ?? ((List.generate(blocks.length, (i) => i)..shuffle()).take(2).toList()..sort());
  final noted = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      title: const Text('Wiederherstellungsschlüssel'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Schreib ihn ab und bewahre ihn getrennt vom Gerät auf. Er ist der einzige Weg zurück, wenn du die PIN vergisst, der Fingerabdruck-Sensor ausfällt oder Android den Geräteschlüssel verwirft. Er ist nicht der Feder-Wiederherstellungsschlüssel.'),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (var i = 0; i < blocks.length; i++) Text('${i + 1}. ${blocks[i]}', style: const TextStyle(fontFamily: 'monospace', fontSize: 16)),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Abbrechen')),
        FilledButton(key: const Key('archive-rec-noted'), onPressed: () => Navigator.pop(context, true), child: const Text('Ich habe ihn abgeschrieben')),
      ],
    ),
  );
  if (noted != true || !context.mounted) return null;
  final inputs = [for (final _ in indices) TextEditingController()];
  String? error;
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => StatefulBuilder(
      builder: (context, set) => AlertDialog(
        title: const Text('Kurze Kontrolle'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var k = 0; k < indices.length; k++)
                TextField(
                  key: Key('archive-rec-$k'),
                  controller: inputs[k],
                  autocorrect: false,
                  enableSuggestions: false,
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(labelText: 'Block ${indices[k] + 1}'),
                ),
              if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Abbrechen')),
          FilledButton(
            key: const Key('archive-rec-check'),
            onPressed: () {
              for (var k = 0; k < indices.length; k++) {
                if (inputs[k].text.trim().toUpperCase() != blocks[indices[k]].toUpperCase()) {
                  set(() => error = 'Block ${indices[k] + 1} stimmt nicht.');
                  return;
                }
              }
              Navigator.pop(context, true);
            },
            child: const Text('Prüfen'),
          ),
        ],
      ),
    ),
  );
  return ok == true ? raw : null;
}

String archiveSize(int b) => b >= 1 << 30
    ? '${(b / (1 << 30)).toStringAsFixed(2)} GB'
    : b >= 1 << 20
    ? '${(b / (1 << 20)).toStringAsFixed(1)} MB'
    : '${(b / 1024).toStringAsFixed(0)} KB';

/// Fortschritt des laufenden Imports; ohne Dateinamen, deshalb auch bei
/// gesperrtem Archiv sichtbar.
class ArchiveImportProgress extends StatelessWidget {
  const ArchiveImportProgress({super.key, required this.session});
  final ArchiveSession session;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: session.progress,
    builder: (context, p, _) {
      if (p == null) return const SizedBox.shrink();
      return Padding(
        key: const Key('archive-import-progress'),
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LinearProgressIndicator(value: p.total == 0 ? null : p.done / p.total),
            const SizedBox(height: 8),
            Text('${session.progressLabel}: ${p.done} von ${p.total}'),
          ],
        ),
      );
    },
  );
}

/// Vordergrunddienst für lange Arbeiten; ohne Dateinamen.
Future<void> archiveService(bool on, [String text = 'Archiv arbeitet']) async {
  try {
    await SafBackend.invoke(on ? 'ablSvcStart' : 'ablSvcStop', {'uri': 'content://archive', 'text': text});
  } on Object {
    // Läuft auch ohne Dienst, solange Feder offen ist.
  }
}
