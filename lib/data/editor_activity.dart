/// Solange eine Notiz offen ist, hält sich Feder im Hintergrund zurück: auf schwachen
/// Geräten stört sonst jede Nebenarbeit die Stifteingabe.
abstract class EditorActivity {
  const EditorActivity._();

  static var _open = 0;

  static bool get writing => _open > 0;

  static void opened() => _open++;

  static void closed() {
    if (_open > 0) _open--;
  }
}
