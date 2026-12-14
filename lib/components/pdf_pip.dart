import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:saber/data/kino/kino_player_service.dart';

/// PDF als schwebendes Fenster („Bild-in-Bild“) über allen Seiten der App: lässt sich verschieben,
/// in der Größe ändern und auf eine kleine Blase verkleinern, während man in Mail, Notizen usw. weiterarbeitet.
abstract class PdfPip {
  static OverlayEntry? _entry;
  static final _state = ValueNotifier<_PipState?>(null);

  static bool get isOpen => _entry != null;

  /// Zeigt die PDF im Schwebefenster. Ein schon offenes Fenster wird ersetzt.
  static bool show(Uint8List bytes, String name) {
    final overlay = kinoNavigatorKey.currentState?.overlay;
    if (overlay == null) return false;
    close();
    _state.value = _PipState(bytes, name);
    _entry = OverlayEntry(builder: (_) => _PipHost(state: _state));
    overlay.insert(_entry!);
    return true;
  }

  static void close() {
    _entry?.remove();
    _entry?.dispose();
    _entry = null;
    _state.value = null;
  }
}

class _PipState {
  _PipState(this.bytes, this.name);

  final Uint8List bytes;
  final String name;
}

class _PipHost extends StatefulWidget {
  const _PipHost({required this.state});

  final ValueNotifier<_PipState?> state;

  @override
  State<_PipHost> createState() => _PipHostState();
}

class _PipHostState extends State<_PipHost> {
  Offset _pos = const Offset(24, 80);
  Size _size = const Size(340, 460);
  var _mini = false;

  static const _minSize = Size(220, 220);

  @override
  Widget build(BuildContext context) {
    final st = widget.state.value;
    if (st == null) return const SizedBox.shrink();
    final screen = MediaQuery.sizeOf(context);
    final size = Size(_size.width.clamp(_minSize.width, screen.width), _size.height.clamp(_minSize.height, screen.height));
    final extent = _mini ? const Size(64, 64) : size;
    final pos = Offset(_pos.dx.clamp(0, (screen.width - extent.width).clamp(0, double.infinity)).toDouble(), _pos.dy.clamp(0, (screen.height - extent.height).clamp(0, double.infinity)).toDouble());
    final scheme = Theme.of(context).colorScheme;
    return Positioned(
      left: pos.dx,
      top: pos.dy,
      width: extent.width,
      height: extent.height,
      child: _mini
          ? GestureDetector(
              key: const Key('pip-bubble'),
              onPanUpdate: (d) => setState(() => _pos = pos + d.delta),
              onTap: () => setState(() => _mini = false),
              child: Material(
                elevation: 8,
                shape: const CircleBorder(),
                color: scheme.primaryContainer,
                child: Icon(Icons.picture_as_pdf_outlined, color: scheme.onPrimaryContainer, size: 30),
              ),
            )
          : Material(
              key: const Key('pip-window'),
              elevation: 12,
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              color: scheme.surface,
              child: Stack(
                children: [
                  Column(
                    children: [
                      GestureDetector(
                        key: const Key('pip-title'),
                        behavior: HitTestBehavior.opaque,
                        onPanUpdate: (d) => setState(() => _pos = pos + d.delta),
                        child: Container(
                          color: scheme.secondaryContainer,
                          height: 40,
                          padding: const EdgeInsets.only(left: 12),
                          child: Row(
                            children: [
                              Expanded(child: Text(st.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: scheme.onSecondaryContainer))),
                              IconButton(key: const Key('pip-mini'), tooltip: 'Verkleinern', visualDensity: VisualDensity.compact, icon: const Icon(Icons.minimize), onPressed: () => setState(() => _mini = true)),
                              IconButton(key: const Key('pip-close'), tooltip: 'Schließen', visualDensity: VisualDensity.compact, icon: const Icon(Icons.close), onPressed: PdfPip.close),
                            ],
                          ),
                        ),
                      ),
                      Expanded(child: PdfViewer.data(st.bytes, sourceName: st.name)),
                    ],
                  ),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: GestureDetector(
                      key: const Key('pip-resize'),
                      behavior: HitTestBehavior.opaque,
                      onPanUpdate: (d) => setState(() => _size = Size(size.width + d.delta.dx, size.height + d.delta.dy)),
                      child: Container(
                        width: 36,
                        height: 36,
                        alignment: Alignment.bottomRight,
                        padding: const EdgeInsets.all(4),
                        child: Icon(Icons.open_in_full, size: 18, color: scheme.primary),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
