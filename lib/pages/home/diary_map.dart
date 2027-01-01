import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/diary.dart';
import 'package:saber/data/map_cluster.dart';
import 'package:saber/data/routes.dart';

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
            return MarkerLayer(
              markers: [
                for (final c in _clusters(raw, zoom))
                  if (bounds.contains(LatLng(c.lat, c.lon))) _marker(list, c),
              ],
            );
          },
        ),
        const SimpleAttributionWidget(source: Text('© OpenStreetMap-Mitwirkende')),
      ],
    );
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
            leading: const Icon(Icons.menu_book),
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
