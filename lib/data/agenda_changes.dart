import 'package:flutter/foundation.dart';

/// Meldet Änderungen an Terminen, Aufgaben und Nachrichten, damit die Android-Widgets sofort
/// nachziehen (statt erst beim nächsten Laden der Startseite).
abstract class AgendaChanges {
  /// Termin oder Aufgabe wurde in Nextcloud geschrieben oder gelöscht (gesetzt in `main.dart`).
  static VoidCallback? onAgenda;

  static void agendaChanged() {
    try {
      onAgenda?.call();
    } on Object {
      // Das Widget ist nur eine Zugabe.
    }
  }

  /// Zählt hoch, wenn der Nachrichten-Zwischenspeicher geschrieben wurde (gelesen, Stern, neu geladen).
  static final news = ValueNotifier<int>(0);
}
