/// Autofilter: Bereich mit Überschriftenzeile `r1`; je Spalte die ausgeblendeten Anzeigewerte.
class SheetFilter {
  SheetFilter(this.c1, this.r1, this.c2, this.r2, [Map<int, Set<String>>? hide])
    : hide = hide ?? {};

  int c1, r1, c2, r2;
  final Map<int, Set<String>> hide;

  bool get active => hide.values.any((s) => s.isNotEmpty);

  Map<String, dynamic> toJson() => {
    'r': [c1, r1, c2, r2],
    if (active)
      'h': {
        for (final e in hide.entries)
          if (e.value.isNotEmpty) '${e.key}': e.value.toList(),
      },
  };

  static SheetFilter? fromJson(Map<String, dynamic> j) {
    final r = j['r'];
    if (r is! List || r.length != 4) return null;
    final l = r.map((e) => (e as num).toInt()).toList();
    if (l[0] < 0 || l[1] < 0 || l[2] < l[0] || l[3] < l[1]) return null;
    final f = SheetFilter(l[0], l[1], l[2], l[3]);
    (j['h'] as Map?)?.forEach((k, v) {
      final c = int.tryParse('$k');
      if (c != null && v is List) f.hide[c] = {for (final x in v) '$x'};
    });
    return f;
  }
}
