import 'package:material_ui/material_ui.dart';
import 'package:saber/components/dock/feder_dock.dart';

/// Solange [child] da ist, tritt das Dock zurück (nur die Ecke bleibt).
class DockQuiet extends StatefulWidget {
  const DockQuiet({super.key, required this.child});

  final Widget child;

  @override
  State<DockQuiet> createState() => _DockQuietState();
}

class _DockQuietState extends State<DockQuiet> {
  @override
  void initState() {
    super.initState();
    FederDock.suppress();
  }

  @override
  void dispose() {
    FederDock.release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
