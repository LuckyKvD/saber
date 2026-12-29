import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';

/// Fünf eigene SMS-Texte zum Ablehnen eines Anrufs. Gibt die neuen Texte zurück oder null.
class RejectRepliesDialog extends StatefulWidget {
  const RejectRepliesDialog({super.key, required this.texts});

  static const count = 5;
  final List<String> texts;

  @override
  State<RejectRepliesDialog> createState() => _RejectRepliesDialogState();
}

class _RejectRepliesDialogState extends State<RejectRepliesDialog> {
  late final _fields = [
    for (var i = 0; i < RejectRepliesDialog.count; i++) TextEditingController(text: i < widget.texts.length ? widget.texts[i] : ''),
  ];

  @override
  void dispose() {
    for (final f in _fields) {
      f.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('SMS beim Ablehnen'),
    content: SizedBox(
      width: 480,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < _fields.length; i++)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: TextField(
                  contextMenuBuilder: federContextMenu,
                  key: Key('reject-reply-$i'),
                  controller: _fields[i],
                  textCapitalization: TextCapitalization.sentences,
                  maxLength: 160,
                  minLines: 1,
                  maxLines: 3,
                  decoration: InputDecoration(labelText: 'Nachricht ${i + 1}', border: const OutlineInputBorder()),
                ),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
      FilledButton(
        key: const Key('reject-reply-save'),
        onPressed: () => Navigator.of(context).pop([for (final f in _fields) f.text.trim()]),
        child: const Text('Speichern'),
      ),
    ],
  );
}
