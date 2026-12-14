import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

/// A read-only OpenStreetMap view that tracks the filtered GPS fix and displays
/// the server's ordered route, including its snapped start and walkway bends.
class CampusRouteMinimap extends StatefulWidget {
  const CampusRouteMinimap({
    super.key,
    required this.user,
    required this.destination,
    required this.waypoints,
    this.tileProvider,
    this.showBaseMap = true,
  });

  final LatLng? user;
  final LatLng destination;
  final List<LatLng> waypoints;
  final TileProvider? tileProvider;
  final bool showBaseMap;

  @override
  State<CampusRouteMinimap> createState() => _CampusRouteMinimapState();
}

class _CampusRouteMinimapState extends State<CampusRouteMinimap> {
  final _map = MapController();
  bool _ready = false;

  @override
  void didUpdateWidget(CampusRouteMinimap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.user == widget.user && oldWidget.destination == widget.destination) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _ready) _map.move(widget.user ?? widget.destination, _map.camera.zoom);
    });
  }

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FlutterMap(
        mapController: _map,
        options: MapOptions(
          initialCenter: widget.user ?? widget.destination,
           initialZoom: widget.showBaseMap ? 18 : 21,
          onMapReady: () => _ready = true,
          interactionOptions:
              const InteractionOptions(flags: InteractiveFlag.none),
        ),
        children: [
          if (widget.showBaseMap) TileLayer(
            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
            userAgentPackageName: 'edu.msutcto.navar',
            tileProvider: widget.tileProvider,
          ),
          if (widget.waypoints.length > 1)
            PolylineLayer(polylines: [
              Polyline(
                points: widget.waypoints,
                strokeWidth: 4,
                color: const Color(0xFF720044),
              ),
            ]),
          MarkerLayer(markers: [
            Marker(
              point: widget.destination,
              width: 22,
              height: 22,
              child: const Icon(Icons.location_pin,
                  color: Color(0xFFFFB300), size: 22),
            ),
             if (widget.user case final user?) Marker(
               point: user,
              width: 20,
              height: 20,
              child: const Icon(
                Icons.my_location,
                color: Colors.blue,
                size: 18,
                semanticLabel: 'Your current location',
              ),
            ),
          ]),
          if (widget.showBaseMap) const Align(
            alignment: Alignment.bottomRight,
            child: ColoredBox(
              color: Colors.white,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 3, vertical: 1),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('© OpenStreetMap contributors',
                      style: TextStyle(color: Colors.black87, fontSize: 9)),
                ),
              ),
            ),
          ),
        ],
      );
}
