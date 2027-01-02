import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/diary.dart';
import 'package:saber/data/flight_path.dart';
import 'package:saber/data/map_cluster.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/weather/weather_places.dart';
import 'package:saber/data/weather/weather_service.dart';

typedef _Place = ({String path, DateTime day, DiaryLocation location});

/// Weltkarte mit allen Tagebuch-Orten (Kartenkacheln von OpenStreetMap).
/// Nahe Einträge werden zu einem Kreis mit Anzahl zusammengefasst.
class DiaryMapPage extends StatefulWidget {
  const new({super.key});

  @override
  State<DiaryMapPage> createState() => _DiaryMapPageState();
}

class _DiaryMapPageState extends State<DiaryMapPage> {
  static const _maxZoom = 18.0;

  List<_Place>? places;
  final _controller = MapController();

  WxPlace? _home = _readHome();

  static WxPlace? _readHome() {
    try {
      final raw = stows.diaryHome.value;
      return raw.isEmpty ? null : WxPlace.fromJson(jsonDecode(raw));
    } on FormatException {
      return null;
    }
  }

  Future<void> _chooseHome() async {
    final picked = await showDialog<({WxPlace? place})>(
      useRootNavigator: false,
      context: context,
      builder: (_) => _HomeDialog(current: _home),
    );
    if (picked == null || !mounted) return;
    final place = picked.place;
    stows.diaryHome.value = place == null ? '' : jsonEncode(place.toJson());
    setState(() => _home = place);
    final list = places;
    if (place == null || list == null || list.isEmpty) return;
    _controller.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints([LatLng(place.lat, place.lon), for (final e in list) LatLng(e.location.lat, e.location.lon)]),
        padding: const EdgeInsets.all(48),
        maxZoom: 12,
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    Diary.allPlaces().then((value) {
      if (mounted) setState(() => places = value);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  static String _fmt(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}.${two(d.month)}.${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    final list = places;
    return Scaffold(
      appBar: AppBar(
        title: Text(list == null || list.isEmpty ? 'Tagebuch-Karte' : 'Tagebuch-Karte · ${list.length} Einträge'),
        actions: [
          IconButton(
            key: const Key('diary-home'),
            tooltip: _home == null ? 'Heimatort festlegen' : 'Heimatort: ${_home!.name}',
            icon: Icon(_home == null ? Icons.add_home_outlined : Icons.home),
            onPressed: _chooseHome,
          ),
        ],
      ),
      body: list == null
          ? const Center(child: CircularProgressIndicator())
          : list.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Noch keine Orte gespeichert. Orte werden beim ersten '
                  'Schreiben am jeweiligen Tag erfasst.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : _map(list),
    );
  }

  Widget _map(List<_Place> list) {
    final points = [for (final e in list) LatLng(e.location.lat, e.location.lon)];
    final raw = [for (final e in list) (e.location.lat, e.location.lon)];
    final same = points.every((p) => p == points.first);
    final options = same
        ? MapOptions(initialCenter: points.first, initialZoom: 10, maxZoom: _maxZoom)
        : MapOptions(
            initialCameraFit: CameraFit.bounds(
              bounds: LatLngBounds.fromPoints(points),
              padding: const EdgeInsets.all(48),
              maxZoom: 12,
            ),
            maxZoom: _maxZoom,
          );
    return FlutterMap(
      mapController: _controller,
      options: options,
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'de.luckykvd.feder',
        ),
        Builder(
          builder: (context) {
            // Nur neu gruppieren, wenn sich die Zoomstufe ändert; gezeichnet wird nur das Sichtbare.
            final camera = MapCamera.of(context);
            final zoom = camera.zoom.floorToDouble();
            final bounds = camera.visibleBounds;
            final clusters = _clusters(raw, zoom);
            final markers = MarkerLayer(
              markers: [
                for (final c in clusters)
                  if (bounds.contains(LatLng(c.lat, c.lon))) _marker(list, c),
              ],
            );
            final home = _home;
            if (home == null) return markers;
            return Stack(fit: StackFit.expand, children: [..._flights(camera, (home.lat, home.lon), clusters), markers]);
          },
        ),
        const SimpleAttributionWidget(source: Text('© OpenStreetMap-Mitwirkende')),
      ],
    );
  }

  /// Gestrichelte Bögen vom Heimatort zu den Orten, darauf die Luftlinie.
  /// Beschriftet wird, wo Platz ist: weite Strecken zuerst, ohne Überlappen.
  List<Widget> _flights(MapCamera camera, (double, double) home, List<MapCluster> clusters) {
    final flights = [
      for (final c in clusters)
        if (FlightPath.km(home, (c.lat, c.lon)) >= 1) (km: FlightPath.km(home, (c.lat, c.lon)), arc: FlightPath.bow(home, (c.lat, c.lon))),
    ]..sort((a, b) => b.km.compareTo(a.km));
    final from = camera.latLngToScreenOffset(LatLng(home.$1, home.$2));
    final used = <Offset>[];
    final labels = <Marker>[];
    for (final f in flights) {
      final mid = f.arc[f.arc.length ~/ 2];
      final point = LatLng(mid.$1, mid.$2);
      final at = camera.latLngToScreenOffset(point);
      if ((at - from).distance < 44 || used.any((u) => (u.dx - at.dx).abs() < 80 && (u.dy - at.dy).abs() < 26)) continue;
      used.add(at);
      labels.add(
        Marker(
          point: point,
          width: 82,
          height: 24,
          child: IgnorePointer(
            child: Container(
              alignment: Alignment.center,
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.red)),
              child: Text(
                FlightPath.label(f.km),
                style: const TextStyle(color: Colors.black, fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ),
      );
    }
    return [
      PolylineLayer(
        polylines: [
          for (final f in flights)
            Polyline(
              points: [for (final p in f.arc) LatLng(p.$1, p.$2)],
              color: Colors.red,
              strokeWidth: 2.5,
              pattern: StrokePattern.dashed(segments: const [10, 7]),
            ),
        ],
      ),
      MarkerLayer(
        markers: [
          ...labels,
          Marker(point: LatLng(home.$1, home.$2), width: 36, height: 36, child: const Icon(Icons.home, color: Colors.red, size: 32)),
        ],
      ),
    ];
  }

  double? _clusterZoom;
  List<MapCluster> _cache = const [];

  List<MapCluster> _clusters(List<(double, double)> raw, double zoom) {
    if (_clusterZoom != zoom) {
      _clusterZoom = zoom;
      _cache = clusterPoints(raw, zoom);
    }
    return _cache;
  }

  Marker _marker(List<_Place> list, MapCluster c) {
    final single = c.count == 1;
    return Marker(
      point: LatLng(c.lat, c.lon),
      width: 44,
      height: 44,
      child: GestureDetector(
        onTap: () => _tap(list, c),
        child: single
            ? const Icon(Icons.location_on, color: Colors.red, size: 36)
            : Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Colors.red,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2),
                ),
                child: Text(
                  '${c.count}',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ),
      ),
    );
  }

  void _tap(List<_Place> list, MapCluster c) {
    final items = [for (final i in c.indices) list[i]];
    final points = [for (final p in items) LatLng(p.location.lat, p.location.lon)];
    final zoom = _controller.camera.zoom;
    // Große Gruppen erst heranzoomen; kleine oder am selben Ort liegende als Liste zeigen.
    if (items.length > 8 && zoom < _maxZoom - 1 && points.any((p) => p != points.first)) {
      _controller.fitCamera(
        CameraFit.bounds(bounds: LatLngBounds.fromPoints(points), padding: const EdgeInsets.all(64), maxZoom: _maxZoom),
      );
      return;
    }
    _showList(items);
  }

  void _showList(List<_Place> items) {
    showModalBottomSheet<void>(
      useRootNavigator: false,
      context: context,
      builder: (sheetContext) => SafeArea(
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: items.length,
          itemBuilder: (_, i) => ListTile(
            leading: _EntryPicture(key: ValueKey(items[i].path), path: items[i].path),
            title: Text('Eintrag vom ${_fmt(items[i].day)}'),
            subtitle: Text(items[i].location.shownLabel),
            onTap: () {
              Navigator.of(sheetContext).pop();
              context.push(RoutePaths.editFilePath(items[i].path));
            },
          ),
        ),
      ),
    );
  }
}

/// Ortssuche für den Heimatort. Ergebnis: gewählter Ort, `place: null` zum Entfernen.
class _HomeDialog extends StatefulWidget {
  const new({required this.current});

  final WxPlace? current;

  @override
  State<_HomeDialog> createState() => _HomeDialogState();
}

class _HomeDialogState extends State<_HomeDialog> {
  final _text = TextEditingController();
  List<WxPlace>? _found;
  var _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    setState(() => _busy = true);
    final found = await Weather.instance.searchPlaces(_text.text);
    if (mounted) {
      setState(() {
        _busy = false;
        _found = found;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final found = _found;
    return AlertDialog(
      title: const Text('Heimatort'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const Key('diary-home-text'),
                contextMenuBuilder: federContextMenu,
                controller: _text,
                autofocus: true,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _search(),
                decoration: InputDecoration(
                  labelText: widget.current == null ? 'Ortsname' : 'Ortsname (bisher: ${widget.current!.name})',
                  suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: _search),
                ),
              ),
              if (_busy) const LinearProgressIndicator(),
              if (!_busy && found != null && found.isEmpty)
                const Padding(padding: EdgeInsets.only(top: 12), child: Text('Nichts gefunden (oder kein Netz).')),
              if (found != null)
                for (final p in found)
                  ListTile(
                    title: Text(p.name),
                    subtitle: Text(p.detail),
                    onTap: () => Navigator.pop(context, (place: p)),
                  ),
            ],
          ),
        ),
      ),
      actions: [
        if (widget.current != null)
          TextButton(onPressed: () => Navigator.pop(context, (place: null)), child: const Text('Entfernen')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
      ],
    );
  }
}

/// Foto des Eintrags für die Liste (dasselbe wie auf der Kalenderkachel), sonst das Buch.
class _EntryPicture extends StatefulWidget {
  const new({super.key, required this.path});

  final String path;

  @override
  State<_EntryPicture> createState() => _EntryPictureState();
}

class _EntryPictureState extends State<_EntryPicture> {
  late final Future<Uint8List?> _photo = Diary.calendarPhoto(widget.path);

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 56,
    child: FutureBuilder(
      future: _photo,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null) return const Icon(Icons.menu_book);
        return ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.memory(bytes, fit: BoxFit.cover, cacheWidth: 200, gaplessPlayback: true),
        );
      },
    ),
  );
}
