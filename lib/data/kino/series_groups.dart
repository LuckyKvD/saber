import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/kino/kino_parse.dart';
import 'package:saber/data/kino/media_save_plan.dart';

/// Fasst Folgen derselben Serie zusammen, auch wenn die Dateinamen voneinander
/// abweichen (mit und ohne Jahr, andere Satzzeichen).
///
/// Zusammen gehört, was im selben Serienordner liegt, und was denselben Namen
/// trägt. Zwei Serien gleichen Namens mit verschiedenen Jahren bleiben getrennt.
/// Ergebnis: Schlüssel (`s|Titel|Jahr`) → Folgen, je Serie eine Liste von
/// Schlüsseln.
List<Map<String, List<KinoFile>>> groupSeries(Iterable<KinoFile> episodes) {
  final groups = <String, List<KinoFile>>{};
  for (final f in episodes) {
    (groups['s|${f.name.key}'] ??= []).add(f);
  }
  final keys = groups.keys.toList();
  final parent = {for (final k in keys) k: k};
  String root(String k) => parent[k] == k ? k : parent[k] = root(parent[k]!);
  final years = <String, Set<int>>{for (final k in keys) k: {?groups[k]!.first.name.year}};
  void union(String a, String b) {
    final ra = root(a), rb = root(b);
    if (ra == rb) return;
    parent[rb] = ra;
    years[ra]!.addAll(years[rb]!);
  }

  String norm(String title) {
    final n = MediaSavePlan.seriesKey(title);
    return n.isEmpty ? title.toLowerCase() : n;
  }

  // 1. Gleicher Serienordner.
  final season = RegExp(r'^(season|staffel)[ ._-]*\d+$', caseSensitive: false);
  String folderOf(KinoFile f) {
    final parts = f.rel.split('/')..removeLast();
    if (parts.isNotEmpty && season.hasMatch(parts.last.trim())) parts.removeLast();
    return parts.join('/');
  }

  final byFolder = <String, List<String>>{};
  for (final k in keys) {
    final folders = {for (final f in groups[k]!) folderOf(f)};
    if (folders.length == 1 && folders.first.isNotEmpty) (byFolder[folders.first] ??= []).add(k);
  }
  for (final e in byFolder.entries) {
    final name = e.key.substring(e.key.lastIndexOf('/') + 1);
    // Sammelordner wie „Serien“ zählen nicht: Der Ordner muss wie die Serie heißen.
    if (!e.value.any((k) => norm(groups[k]!.first.name.title) == norm(name))) continue;
    final folderYear = splitTitleYear(name).year;
    final all = {for (final k in e.value) ?groups[k]!.first.name.year};
    final fitting = [
      for (final k in e.value)
        if (all.length < 2 || groups[k]!.first.name.year == null || groups[k]!.first.name.year == folderYear) k,
    ];
    for (final k in fitting.skip(1)) {
      union(fitting.first, k);
    }
  }

  // 2. Gleicher Name, höchstens ein Jahr.
  final byName = <String, List<String>>{};
  for (final k in keys) {
    (byName[norm(groups[k]!.first.name.title)] ??= []).add(k);
  }
  for (final same in byName.values) {
    final all = {for (final k in same) ...years[root(k)]!};
    if (all.length > 1) continue;
    for (final k in same.skip(1)) {
      union(same.first, k);
    }
  }

  final out = <String, Map<String, List<KinoFile>>>{};
  for (final k in keys) {
    (out[root(k)] ??= {})[k] = groups[k]!;
  }
  return out.values.toList();
}
