import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/move/move_state.dart';

/// Befinden-Abfrage: bis zu dreimal am Tag, mit drei Gesichtern und freiem Text.
/// Alles liegt im Bewegungs-Stand (erst auf dem Gerät, später in der Nextcloud), auch ohne Netz.
enum MoodSlot {
  morning('Morgens', 6 * 60),
  noon('Mittags', 12 * 60),
  evening('Abends', 19 * 60);

  const MoodSlot(this.label, this.defaultMinute);
  final String label;
  final int defaultMinute;

  /// Zu welcher Abfrage ein freiwilliger Eintrag um diese Uhrzeit gehört.
  static MoodSlot at(DateTime now) => now.hour < 11 ? morning : (now.hour < 17 ? noon : evening);
}

enum Mood {
  good('😀', 'gut'),
  medium('😐', 'mittel'),
  bad('😣', 'mies');

  const Mood(this.emoji, this.label);
  final String emoji, label;
}

class MoodEntry {
  const MoodEntry(this.day, this.slot, this.device, this.mood, this.text);
  final String day, device, text;
  final MoodSlot slot;
  final Mood mood;

  String get key => '${MoodLog.prefix}$day/${slot.name}/$device';
}

/// Zeiten der Abfragen (Minuten seit Mitternacht, -1 = aus) und ob die KI die Angaben sieht.
class MoodConfig {
  const MoodConfig(this.minutes, {this.ai = true});
  final List<int> minutes;
  final bool ai;

  static MoodConfig of(MoveState state) {
    final raw = state.value(MoodLog.configKey);
    final map = raw is Map ? raw : const {};
    final times = map['t'];
    return MoodConfig([
      for (final s in MoodSlot.values)
        times is List && times.length > s.index && times[s.index] is int ? times[s.index] as int : s.defaultMinute,
    ], ai: map['ai'] != false);
  }

  Map<String, Object?> toJson() => {'t': minutes, 'ai': ai};
}

abstract class MoodLog {
  static const prefix = 'health/mood/';
  static const configKey = 'health/moodconfig';

  static String dayKey(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Neueste zuerst. Je Gerät ein eigener Eintrag, damit beim Abgleich nichts verloren geht.
  static List<MoodEntry> all(MoveState state) {
    final out = <MoodEntry>[];
    for (final e in state.withPrefix(prefix).entries) {
      final parts = e.key.split('/');
      final v = e.value;
      if (parts.length != 3 || v is! Map) continue;
      final slot = MoodSlot.values.where((s) => s.name == parts[1]).firstOrNull;
      final m = v['m'];
      if (slot == null || m is! int || m < 0 || m >= Mood.values.length) continue;
      out.add(MoodEntry(parts[0], slot, parts[2], Mood.values[m], v['t'] is String ? v['t'] as String : ''));
    }
    return out..sort((a, b) {
      final day = b.day.compareTo(a.day);
      return day != 0 ? day : b.slot.index.compareTo(a.slot.index);
    });
  }

  static bool answered(MoveState state, DateTime day, MoodSlot slot) {
    final k = dayKey(day);
    return all(state).any((e) => e.day == k && e.slot == slot);
  }

  static Future<bool> save(MoveRepo repo, DateTime day, MoodSlot slot, Mood mood, String text) =>
      repo.set('$prefix${dayKey(day)}/${slot.name}/${repo.device()}', {'m': mood.index, 't': text.trim()});

  static Future<bool> delete(MoveRepo repo, MoodEntry e) => repo.set(e.key, null);

  /// Zeilen für die KI: die letzten 30 Tage, leer wenn ausgeschaltet.
  static List<String> lines(MoveState state, DateTime now) {
    if (!MoodConfig.of(state).ai) return const [];
    final from = dayKey(DateTime(now.year, now.month, now.day - 29));
    final recent = all(state).where((e) => e.day.compareTo(from) >= 0).toList();
    if (recent.isEmpty) return const [];
    String cut(String t) => t.length > 200 ? t.substring(0, 200) : t;
    return [
      'Befinden nach eigener Angabe (letzte 30 Tage):',
      for (final e in recent.reversed) '${e.day} ${e.slot.label.toLowerCase()}: ${e.mood.label}${e.text.isEmpty ? '' : ' – ${cut(e.text)}'}',
    ];
  }
}
