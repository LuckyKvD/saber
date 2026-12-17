import 'package:material_ui/material_ui.dart';
import 'package:saber/data/app_restart.dart';

/// Erster Punkt in den Einstellungen: Feder neu starten. Speichert vorher alle offenen Notizen.
class RestartSettingsTile extends StatelessWidget {
  const RestartSettingsTile({super.key});

  static Future<void> run(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final ok = await showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Feder neu starten?'),
        content: const Text(
          'Feder speichert zuerst alle offenen Notizen und startet dann neu. '
          'Das dauert nur einen Moment.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
          FilledButton(
            key: const Key('restart-confirm'),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Neu starten'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;

    final failed = await AppRestart.saveAll();
    if (!context.mounted) return;
    if (failed.isNotEmpty) {
      final force = await showDialog<bool>(useRootNavigator: false, 
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Nicht alles gespeichert'),
          content: Text(
            'Gespeichert werden konnte nicht: ${failed.join(', ')}. '
            'Bei einem Neustart gehen die letzten Änderungen daran verloren.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Nicht neu starten')),
            TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Trotzdem neu starten')),
          ],
        ),
      );
      if (force != true) return;
    }
    final started = await AppRestart.restartNow();
    if (!started) {
      messenger?.showSnackBar(const SnackBar(content: Text('Neustart ist auf diesem Gerät nicht möglich.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      key: const Key('settings-restart'),
      leading: const Icon(Icons.restart_alt),
      title: const Text('Feder neu starten'),
      subtitle: const Text('Speichert alle offenen Notizen und startet Feder dann neu, falls etwas hängt.'),
      onTap: () => run(context),
    );
  }
}
