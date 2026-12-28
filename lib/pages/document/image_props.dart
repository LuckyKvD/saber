import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:flutter/material.dart';
import 'package:saber/data/documents.dart';

const _ptPerCm = 28.3465;

String _cm(double pt) => (pt / _ptPerCm).toStringAsFixed(2).replaceAll('.', ',');

double? _num(String s) => double.tryParse(s.trim().replaceAll(',', '.'));

/// Dialog „Bild-Eigenschaften“. Ändert [meta] bei OK und gibt dann true
/// zurück. [allowFree] = false schaltet die freie Platzierung ab.
Future<bool> showImageProps(BuildContext context, DocImage meta) async {
  final w = TextEditingController(text: _cm(meta.wPt));
  final r = TextEditingController(text: meta.rot.toStringAsFixed(0));
  final x = TextEditingController(text: _cm(meta.x));
  final y = TextEditingController(text: _cm(meta.y));
  var mode = meta.mode;
  var hrel = meta.hrel;
  var vrel = meta.vrel;
  final ok = await showDialog<bool>(useRootNavigator: false, 
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: Text(meta.shape != null ? 'Größe und Lage' : 'Bild'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(contextMenuBuilder: federContextMenu, 
                      controller: w,
                      decoration: const InputDecoration(labelText: 'Breite (cm)'),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(contextMenuBuilder: federContextMenu, 
                      controller: r,
                      decoration: const InputDecoration(labelText: 'Drehung (Grad)'),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text('Platzierung'),
              DropdownButton<String>(
                isExpanded: true,
                value: mode,
                items: const [
                  DropdownMenuItem(value: 'inline', child: Text('Im Text (wie ein Zeichen)')),
                  DropdownMenuItem(value: 'wrap', child: Text('Text läuft um das Bild herum')),
                  DropdownMenuItem(value: 'tb', child: Text('Text nur oberhalb und unterhalb')),
                  DropdownMenuItem(value: 'free', child: Text('Vor dem Text (ohne Umfluss)')),
                ],
                onChanged: (v) => set(() => mode = v ?? mode),
              ),
              if (mode != 'inline') ...[
                const Text('Waagerecht gemessen von'),
                DropdownButton<String>(
                  isExpanded: true,
                  value: hrel,
                  items: const [
                    DropdownMenuItem(value: 'margin', child: Text('linkem Textrand')),
                    DropdownMenuItem(value: 'page', child: Text('linker Seitenkante')),
                  ],
                  onChanged: (v) => set(() => hrel = v ?? hrel),
                ),
                const Text('Senkrecht gemessen von'),
                DropdownButton<String>(
                  isExpanded: true,
                  value: vrel,
                  items: const [
                    DropdownMenuItem(value: 'para', child: Text('Oberkante des Absatzes')),
                    DropdownMenuItem(value: 'margin', child: Text('oberem Textrand')),
                    DropdownMenuItem(value: 'page', child: Text('oberer Seitenkante')),
                  ],
                  onChanged: (v) => set(() => vrel = v ?? vrel),
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(contextMenuBuilder: federContextMenu, 
                        controller: x,
                        decoration: const InputDecoration(labelText: 'Abstand links (cm)'),
                        keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(contextMenuBuilder: federContextMenu, 
                        controller: y,
                        decoration: const InputDecoration(labelText: 'Abstand oben (cm)'),
                        keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Abbrechen')),
          TextButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('OK')),
        ],
      ),
    ),
  );
  if (ok != true) return false;
  final aspect = meta.hPt / meta.wPt;
  final nw = _num(w.text);
  if (nw != null && nw > 0.3) {
    meta.wPt = (nw * _ptPerCm).clamp(8.0, 2000.0).toDouble();
    meta.hPt = meta.wPt * aspect;
  }
  meta.rot = (_num(r.text) ?? meta.rot) % 360;
  meta.mode = mode;
  meta.hrel = hrel;
  meta.vrel = vrel;
  if (mode != 'inline') {
    meta.x = (_num(x.text) ?? meta.x / _ptPerCm) * _ptPerCm;
    meta.y = (_num(y.text) ?? meta.y / _ptPerCm) * _ptPerCm;
  }
  return true;
}
