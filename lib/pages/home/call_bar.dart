import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/phone_state.dart';

/// Liegt über der App: bei klingelndem oder laufendem Anruf eine Leiste mit Annehmen/Auflegen.
class CallBarOverlay extends StatefulWidget {
  const CallBarOverlay({super.key, required this.child});

  final Widget child;

  @override
  State<CallBarOverlay> createState() => _CallBarOverlayState();
}

class _CallBarOverlayState extends State<CallBarOverlay> with WidgetsBindingObserver {
  final svc = PhoneState.instance;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    svc.addListener(_changed);
    svc.start(); // hört nur zu, wenn die Berechtigungen schon erteilt sind
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) svc.refresh();
  }

  var _ticks = 0;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    svc.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    _tick?.cancel();
    // Solange die Leiste steht, wird der Zustand alle 3 Sekunden beim Telefon nachgefragt.
    _tick = svc.state != CallState.idle
        ? Timer.periodic(const Duration(seconds: 1), (_) {
            if (!mounted) return;
            if (++_ticks % 3 == 0) svc.refresh();
            setState(() {});
          })
        : null;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      textDirection: TextDirection.ltr,
      children: [
        Positioned.fill(child: widget.child),
        // Mit Mini-Leiste zeigt Feder nur noch klingelnde Anrufe selbst; das Gespräch zeigt die Mini-Leiste.
        if (svc.state != CallState.idle && !(svc.nativeUi && svc.state == CallState.active))
          Positioned(
            left: 8,
            right: 8,
            top: MediaQuery.paddingOf(context).top + 4,
            child: Directionality(textDirection: TextDirection.ltr, child: CallBar(state: svc.state, since: svc.since)),
          ),
      ],
    );
  }
}

class CallBar extends StatelessWidget {
  const CallBar({super.key, required this.state, this.since});

  final CallState state;
  final DateTime? since;

  @override
  Widget build(BuildContext context) {
    final ringing = state == CallState.ringing;
    final svc = PhoneState.instance;
    final label = ringing ? 'Eingehender Anruf' : 'Im Gespräch ${since == null ? '' : PhoneState.duration(DateTime.now().difference(since!))}';
    return Material(
      key: const Key('call-bar'),
      elevation: 8,
      color: const Color(0xFF1B1B1F),
      borderRadius: BorderRadius.circular(28),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(
          children: [
            Icon(ringing ? Icons.ring_volume : Icons.call, color: const Color(0xFF66BB6A)),
            const SizedBox(width: 10),
            Expanded(child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 16))),
            if (ringing)
              IconButton.filled(
                key: const Key('call-answer'),
                tooltip: 'Annehmen',
                style: IconButton.styleFrom(backgroundColor: const Color(0xFF2E7D32), foregroundColor: Colors.white),
                icon: const Icon(Icons.call),
                onPressed: svc.answer,
              ),
            const SizedBox(width: 8),
            IconButton.filled(
              key: const Key('call-hangup'),
              tooltip: ringing ? 'Ablehnen' : 'Auflegen',
              style: IconButton.styleFrom(backgroundColor: const Color(0xFFC62828), foregroundColor: Colors.white),
              icon: const Icon(Icons.call_end),
              onPressed: svc.hangup,
            ),
          ],
        ),
      ),
    );
  }
}
