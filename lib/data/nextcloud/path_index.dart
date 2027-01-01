/// Schnelles Nachschlagen in einer Menge nach ihrem Pfad. Bei zehntausenden Dateien
/// dauert die Suche Element für Element beim Abgleich viel zu lange.
class PathIndex<T> {
  PathIndex(this.pathOf);

  final String Function(T) pathOf;
  final _map = <String, T>{};
  Set<T>? _source;
  int _length = -1;

  /// Baut den Index neu, wenn [items] eine andere Menge ist oder sich ihre Größe geändert hat.
  T? lookup(Set<T> items, String path) {
    if (!identical(items, _source) || items.length != _length) {
      _map.clear();
      for (final item in items) {
        _map[pathOf(item)] = item;
      }
      _source = items;
      _length = items.length;
    }
    return _map[path];
  }

  /// Ersetzt [old] in [items] durch [item] und hält den Index dabei aktuell.
  void replace(Set<T> items, T? old, T item) {
    final current = identical(items, _source) && items.length == _length;
    if (old != null) items.remove(old);
    items.add(item);
    if (!current) return;
    _map[pathOf(item)] = item;
    _length = items.length;
  }
}
