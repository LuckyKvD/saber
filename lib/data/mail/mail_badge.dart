import 'package:flutter/foundation.dart';

/// Zahl der ungelesenen E-Mails für die rote Zahl am Reiter „Organizer“.
/// `null` = kein Postfach eingerichtet (Zahl bleibt unsichtbar). Der E-Mail-Teil selbst folgt.
class MailBadge {
  MailBadge._();

  static final ValueNotifier<int?> unread = ValueNotifier<int?>(null);
}
