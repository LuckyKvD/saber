import 'package:saber/data/mail/mail_db.dart';

/// Ein Eintrag im Ordnerbaum. [folder] ist null bei Zwischenebenen, die der
/// Server nicht auswählbar meldet (sie dienen nur zum Auf- und Zuklappen).
class FolderNode {
  FolderNode({required this.path, required this.label, required this.depth, required this.parent, this.folder});
  final String path;
  final String label;
  final int depth;
  final String? parent;
  final MailFolder? folder;
  bool hasChildren = false;
}

/// Baut aus der flachen Ordnerliste einen Baum (Vorordnung: Eltern vor Kindern).
/// Sonderordner (Posteingang usw.) stehen vorn, sonst alphabetisch.
List<FolderNode> buildFolderTree(List<MailFolder> folders) {
  final sep = folders.map((f) => f.sep).firstWhere((s) => s.isNotEmpty, orElse: () => '');
  final byPath = {for (final f in folders) f.path: f};
  final nodes = <String, FolderNode>{};
  final children = <String?, List<String>>{};

  String? parentOf(String p) {
    if (sep.isEmpty) return null;
    final i = p.lastIndexOf(sep);
    return i <= 0 ? null : p.substring(0, i);
  }

  void ensure(String p) {
    if (nodes.containsKey(p)) return;
    final parent = parentOf(p);
    if (parent != null) ensure(parent);
    final label = sep.isEmpty ? p : p.substring(p.lastIndexOf(sep) + 1);
    nodes[p] = FolderNode(path: p, label: label.isEmpty ? p : label, depth: 0, parent: parent, folder: byPath[p]);
    (children[parent] ??= []).add(p);
    if (parent != null) nodes[parent]!.hasChildren = true;
  }

  for (final f in folders) {
    ensure(f.path);
  }

  int rank(String p) => byPath[p]?.sortRank ?? 10;
  final out = <FolderNode>[];
  void walk(String? parent, int depth) {
    final list = [...?children[parent]]
      ..sort((a, b) {
        final r = rank(a).compareTo(rank(b));
        return r != 0 ? r : a.toLowerCase().compareTo(b.toLowerCase());
      });
    for (final p in list) {
      final n = nodes[p]!;
      final copy = FolderNode(path: n.path, label: n.label, depth: depth, parent: n.parent, folder: n.folder)..hasChildren = n.hasChildren;
      out.add(copy);
      walk(p, depth + 1);
    }
  }

  walk(null, 0);
  return out;
}

/// Sichtbare Einträge: Ein Knoten erscheint nur, wenn alle Vorfahren aufgeklappt sind.
List<FolderNode> visibleFolderNodes(List<FolderNode> tree, Set<String> expanded) {
  final open = <String?>{null};
  final out = <FolderNode>[];
  for (final n in tree) {
    if (!open.contains(n.parent)) continue;
    out.add(n);
    if (expanded.contains(n.path)) open.add(n.path);
  }
  return out;
}
