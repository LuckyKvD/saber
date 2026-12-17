import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:flutter/material.dart';
import 'package:saber/data/sheet/sheet_validation.dart';

/// Ergebnis des Dialogs: `remove` = Regel entfernen, sonst die neue Regel.
class ValidationResult {
  const ValidationResult(this.rule);
  final DataValidation? rule;
}

/// Dialog „Datenüberprüfung“. [current] ist die bestehende Regel der Zelle (oder null).
Future<ValidationResult?> showValidationDialog(
  BuildContext context, {
  required DataValidation? current,
  required int c1,
  required int r1,
  required int c2,
  required int r2,
}) {
  return showDialog<ValidationResult>(useRootNavigator: false, 
    context: context,
    builder: (c) => _ValidationDialog(current: current, c1: c1, r1: r1, c2: c2, r2: r2),
  );
}

class _ValidationDialog extends StatefulWidget {
  const _ValidationDialog({required this.current, required this.c1, required this.r1, required this.c2, required this.r2});
  final DataValidation? current;
  final int c1, r1, c2, r2;

  @override
  State<_ValidationDialog> createState() => _ValidationDialogState();
}

class _ValidationDialogState extends State<_ValidationDialog> {
  late String _kind = widget.current?.kind ?? 'list';
  late String _op = widget.current?.op ?? 'between';
  late bool _blank = widget.current?.allowBlank ?? true;
  late bool _stop = widget.current?.stop ?? true;
  late final _a = TextEditingController(text: widget.current?.a ?? '');
  late final _b = TextEditingController(text: widget.current?.b ?? '');
  late final _msg = TextEditingController(text: widget.current?.message ?? '');

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    _msg.dispose();
    super.dispose();
  }

  bool get _two => _op == 'between' || _op == 'notBetween';

  @override
  Widget build(BuildContext context) {
    final list = _kind == 'list';
    return AlertDialog(
      title: const Text('Datenüberprüfung'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _kind,
              decoration: const InputDecoration(labelText: 'Erlaubt'),
              items: [for (final e in DataValidation.kindNames.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (v) => setState(() => _kind = v ?? 'list'),
            ),
            if (!list)
              DropdownButtonFormField<String>(
                initialValue: _op,
                decoration: const InputDecoration(labelText: 'Bedingung'),
                items: [for (final e in DataValidation.opNames.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) => setState(() => _op = v ?? 'between'),
              ),
            TextField(contextMenuBuilder: federContextMenu, 
              controller: _a,
              decoration: InputDecoration(
                labelText: list ? 'Einträge (mit ; trennen) oder =Bereich' : (_two ? 'Von' : 'Wert'),
                hintText: list ? 'Ja;Nein;Offen   oder   =Listen!A1:A10' : (_kind == 'date' ? '01.01.2026' : '0'),
              ),
            ),
            if (!list && _two)
              TextField(contextMenuBuilder: federContextMenu, 
                controller: _b,
                decoration: InputDecoration(labelText: 'Bis', hintText: _kind == 'date' ? '31.12.2026' : '100'),
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Leere Zelle erlauben'),
              value: _blank,
              onChanged: (v) => setState(() => _blank = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Falsche Eingabe ablehnen'),
              subtitle: const Text('Aus: nur warnen, Übernehmen bleibt möglich'),
              value: _stop,
              onChanged: (v) => setState(() => _stop = v),
            ),
            TextField(contextMenuBuilder: federContextMenu, controller: _msg, decoration: const InputDecoration(labelText: 'Eigene Fehlermeldung (optional)')),
          ],
        ),
      ),
      actions: [
        if (widget.current != null) TextButton(onPressed: () => Navigator.pop(context, const ValidationResult(null)), child: const Text('Entfernen')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
        FilledButton(
          onPressed: _a.text.trim().isEmpty && !list
              ? null
              : () => Navigator.pop(
                    context,
                    ValidationResult(
                      DataValidation(
                        c1: widget.c1,
                        r1: widget.r1,
                        c2: widget.c2,
                        r2: widget.r2,
                        kind: _kind,
                        op: list ? 'between' : _op,
                        a: _a.text.trim(),
                        b: _two && !list ? _b.text.trim() : '',
                        allowBlank: _blank,
                        stop: _stop,
                        message: _msg.text.trim(),
                      ),
                    ),
                  ),
          child: const Text('Übernehmen'),
        ),
      ],
    );
  }
}
