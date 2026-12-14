import 'package:material_ui/material_ui.dart';

/// Zugfolge als Raster: Nummer | Weiß | Schwarz. [moves] enthält die Züge in Spielreihenfolge (Weiß beginnt).
class MoveList extends StatefulWidget {
  const MoveList({super.key, required this.moves, this.height = 96, this.whiteName = 'Weiß', this.blackName = 'Schwarz'});

  final List<String> moves;
  final double height;
  final String whiteName;
  final String blackName;

  @override
  State<MoveList> createState() => _MoveListState();
}

class _MoveListState extends State<MoveList> {
  final _scroll = ScrollController();

  @override
  void didUpdateWidget(MoveList old) {
    super.didUpdateWidget(old);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rows = (widget.moves.length + 1) ~/ 2;
    const head = TextStyle(color: Colors.white54, fontSize: 12, fontWeight: FontWeight.bold);
    const cell = TextStyle(color: Colors.white, fontSize: 14);
    return Container(
      key: const Key('move-list'),
      height: widget.height,
      margin: const EdgeInsets.symmetric(horizontal: 8),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(8)),
      child: Column(
        children: [
          Row(
            children: [
              const SizedBox(width: 34, child: Text('Nr.', style: head)),
              Expanded(child: Text(widget.whiteName, style: head, overflow: TextOverflow.ellipsis)),
              Expanded(child: Text(widget.blackName, style: head, overflow: TextOverflow.ellipsis)),
            ],
          ),
          Expanded(
            child: rows == 0
                ? const Align(alignment: Alignment.centerLeft, child: Text('Noch kein Zug.', style: TextStyle(color: Colors.white38, fontSize: 12)))
                : ListView.builder(
                    controller: _scroll,
                    itemCount: rows,
                    itemBuilder: (_, i) {
                      final w = widget.moves[i * 2];
                      final b = i * 2 + 1 < widget.moves.length ? widget.moves[i * 2 + 1] : '';
                      final lastRow = i == rows - 1;
                      return Container(
                        color: lastRow ? Colors.white10 : null,
                        padding: const EdgeInsets.symmetric(vertical: 1),
                        child: Row(
                          children: [
                            SizedBox(width: 34, child: Text('${i + 1}.', style: head)),
                            Expanded(child: Text(w, key: Key('move-$i-w'), style: cell)),
                            Expanded(child: Text(b, key: Key('move-$i-b'), style: cell)),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
