import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import '../constants/app_colors.dart';
import '../models/route_model.dart';
import '../services/route_location_matcher.dart';

class RouteFollowingMap extends StatefulWidget {
  const RouteFollowingMap(
      {super.key,
      required this.route,
      required this.position,
      required this.destination,
      required this.nextWaypoint,
      required this.onRecalculate,
      this.tileProvider,
      this.overlayPadding = EdgeInsets.zero,
      this.locationError = false,
      this.recalculating = false,
      this.remainingOnly = false,
      this.showBaseMap = true});
  final EdgeInsets overlayPadding;
  final TileProvider? tileProvider;
  final RouteModel route;
  final Position position;
  final LatLng destination;
  final int nextWaypoint;
  final bool locationError, recalculating;
  final bool remainingOnly;
  final bool showBaseMap;
  final VoidCallback onRecalculate;
  @override
  State<RouteFollowingMap> createState() => _RouteFollowingMapState();
}

class _RouteFollowingMapState extends State<RouteFollowingMap>
    with SingleTickerProviderStateMixin {
  final _map = MapController();
  late RouteLocationMatcher _matcher;
  late RouteLocationMatch _match;
  late LatLng _displayed;
  late final AnimationController _motion = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 650))
    ..addListener(_animate);
  Timer? _freshness;
  bool _follow = true, _ready = false;
  double _from = 0, _to = 0, _displayedAlong = 0;

  @override
  void initState() {
    super.initState();
    _matcher = RouteLocationMatcher(widget.route.waypoints);
    _match = _read();
    _displayed = _match.position;
    _displayedAlong = _match.alongMeters;
    _freshness = Timer.periodic(const Duration(seconds: 1), (_) {
      final next = _read();
      if (next.reliable != _match.reliable) _update(animate: false);
    });
  }

  RouteLocationMatch _read() => _matcher.match(
      LatLng(widget.position.latitude, widget.position.longitude),
      widget.position.accuracy,
      widget.position.timestamp,
      now: DateTime.now(),
      expectedSegment: widget.nextWaypoint - 1,
      locationError: widget.locationError);

  void _animate() {
    final along =
        _from + (_to - _from) * Curves.easeInOut.transform(_motion.value);
    setState(() {
      _displayedAlong = along;
      _displayed = _matcher.pointAt(along);
    });
    _center();
  }

  void _center() {
    if (_ready && _follow) _map.move(_displayed, _map.camera.zoom);
  }

  void _update({bool animate = true}) {
    final previous = _match;
    _motion.stop();
    _match = _read();
    if (animate &&
        previous.snapped &&
        _match.snapped &&
        !MediaQuery.disableAnimationsOf(context)) {
      _from = _displayedAlong;
      _to = _match.alongMeters;
      _motion.forward(from: 0);
    } else {
      setState(() {
        _displayed = _match.position;
        if (!widget.remainingOnly || _match.snapped) {
          _displayedAlong = _match.alongMeters;
        }
      });
      _center();
    }
  }

  @override
  void didUpdateWidget(RouteFollowingMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.route != widget.route) {
      _matcher = RouteLocationMatcher(widget.route.waypoints);
      _displayedAlong = 0;
      _update(animate: false);
    } else if (oldWidget.position != widget.position ||
        oldWidget.nextWaypoint != widget.nextWaypoint ||
        oldWidget.locationError != widget.locationError) {
      _update();
    }
  }

  @override
  void dispose() {
    _freshness?.cancel();
    _motion.dispose();
    _map.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gps = LatLng(widget.position.latitude, widget.position.longitude);
    final accuracy = widget.position.accuracy;
    final points = widget.route.waypoints;
    final remaining = widget.remainingOnly && points.length > 1
        ? <LatLng>[
            _matcher.pointAt(_displayedAlong),
            for (var i = 1; i < points.length; i++)
              if (_matcher.lengths[i] > _displayedAlong) points[i],
          ]
        : points;
    final status = !_match.reliable
        ? 'GPS uncertain - showing last reported position'
        : _match.offRoute
            ? 'You are off route - showing GPS position'
            : _match.snapped
                ? 'Following campus pathway'
                : 'Near route - showing GPS position';
    return Stack(children: [
      FlutterMap(
          mapController: _map,
          options: MapOptions(
              initialCenter: _displayed,
               initialZoom: widget.showBaseMap ? 18 : 21,
              onMapReady: () {
                _ready = true;
              },
              onPositionChanged: (_, hasGesture) {
                if (hasGesture && _follow) setState(() => _follow = false);
              }),
          children: [
             if (widget.showBaseMap) TileLayer(
                tileProvider: widget.tileProvider,
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'msu_tcto_navar_flutter'),
            if (remaining.length > 1) PolylineLayer(polylines: [
              Polyline(
                   points: remaining,
                  color: AppColors.maroon,
                  strokeWidth: 5)
            ]),
            if (!_match.snapped && accuracy.isFinite && accuracy > 0)
              CircleLayer(circles: [
                CircleMarker(
                    point: gps,
                    radius: accuracy,
                    useRadiusInMeter: true,
                    color: Colors.blue.withValues(alpha: .12),
                    borderColor: Colors.blue.withValues(alpha: .45),
                    borderStrokeWidth: 1)
              ]),
            MarkerLayer(markers: [
              Marker(
                  point: _displayed,
                  width: 32,
                  height: 32,
                  child: Semantics(
                      label: _match.snapped
                          ? 'Your position on the pathway'
                          : 'Your reported GPS position',
                      child: Container(
                          decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color:
                                  _match.reliable ? Colors.blue : Colors.orange,
                              border: Border.all(color: Colors.white, width: 4),
                              boxShadow: const [
                            BoxShadow(color: Colors.black38, blurRadius: 6)
                          ])))),
              Marker(
                  point: widget.destination,
                  child: const Icon(Icons.location_on,
                      color: AppColors.maroon, size: 40)),
            ]),
             if (widget.showBaseMap) Padding(
                padding: EdgeInsets.only(bottom: widget.overlayPadding.bottom),
                child: const RichAttributionWidget(attributions: [
                  TextSourceAttribution('OpenStreetMap contributors')
                ])),
          ]),
      Positioned(
          top: widget.overlayPadding.top + 8,
          right: widget.overlayPadding.right + 8,
          child: FloatingActionButton.small(
              heroTag: null,
              tooltip: _follow
                  ? 'Following your location'
                  : 'Resume following your location',
              backgroundColor: Colors.white,
              foregroundColor: _follow ? Colors.blue : Colors.black54,
              onPressed: () {
                setState(() => _follow = true);
                _center();
              },
              child: Icon(
                  _follow ? Icons.my_location : Icons.location_searching))),
      Positioned(
          left: widget.overlayPadding.left + 8,
          right: widget.overlayPadding.right + 8,
          bottom: widget.overlayPadding.bottom + 32,
          child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                  color: const Color(0xE6121820),
                  borderRadius: BorderRadius.circular(12)),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(status,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 12)),
                if (_match.offRoute)
                  TextButton.icon(
                      onPressed:
                          widget.recalculating ? null : widget.onRecalculate,
                      icon: const Icon(Icons.alt_route, size: 16),
                      label: Text(widget.recalculating
                          ? 'Recalculating...'
                          : 'Recalculate route')),
              ]))),
    ]);
  }
}
