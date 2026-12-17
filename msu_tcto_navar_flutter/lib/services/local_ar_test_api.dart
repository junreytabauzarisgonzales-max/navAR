import 'dart:convert';
import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../models/poi_model.dart';
import '../models/route_model.dart';
import 'api_service.dart';

/// A single private, on-device path. The usual navigation screens consume the
/// same RouteModel as they do for a walking route from the campus server.
class LocalArTestApi extends ApiService {
  LocalArTestApi(Iterable<LatLng> waypoints,
      {ApiService? campusApi, this.isHome = false})
      : _waypoints = List.unmodifiable(waypoints),
        _campusApi = campusApi,
        super(dio: campusApi?.client) {
    if (_waypoints.length < 2 ||
        _waypoints.any((p) => !p.latitude.isFinite || p.latitude.abs() > 90 ||
            !p.longitude.isFinite || p.longitude.abs() > 180) ||
        _waypoints.asMap().entries.any((entry) =>
            entry.key > 0 && entry.value == _waypoints[entry.key - 1])) {
      throw ArgumentError('The private AR test path has invalid waypoints.');
    }
  }

  static LocalArTestApi? fromBuild() {
    const home = String.fromEnvironment('NAVAR_HOME_ROUTE');
    const encoded = home != '' ? home : String.fromEnvironment('NAVAR_TEST_ROUTE');
    if (encoded.isEmpty) return null;
    final points = (jsonDecode(encoded) as List<dynamic>).cast<List<dynamic>>();
    return LocalArTestApi(
      points.map((point) =>
          LatLng((point[0] as num).toDouble(), (point[1] as num).toDouble())),
      campusApi: ApiService(),
      isHome: home.isNotEmpty,
    );
  }

  final bool isHome;
  String get _id => isHome ? 'private_home' : 'private_ar_test';
  String get _name => isHome ? 'Home' : 'AR Test Destination';
  static const _distance = Distance(roundResult: false);
  final List<LatLng> _waypoints;
  final ApiService? _campusApi;

  @override
  bool useOnlineMapTilesFor(String destinationId) => destinationId != _id &&
      (_campusApi?.useOnlineMapTilesFor(destinationId) ?? false);

  @override
  Poi get pinnedDestination => Poi(
      id: _id,
      name: _name,
      building: isHome ? 'Home' : '',
      category: 'Facilities',
      floor: '',
      zone: 'Private route',
      position: _waypoints.last,
      description: 'Join your drawn path from anywhere nearby and follow the arrows.');

  @override
  Future<List<Poi>> getPois({String? search, String? category, String? zone,
      double? userLat, double? userLng}) async {
    final poi = pinnedDestination;
    final matches = poi.name.toLowerCase().contains(search?.trim().toLowerCase() ?? '') &&
        (category == null || category == 'All' || category == poi.category) &&
        (zone == null || zone == 'All' || zone == poi.zone);
    final campus = _campusApi;
    if (campus == null) return [if (matches) poi];
    try {
      final places = await campus.getPois(search: search, category: category,
          zone: zone, userLat: userLat, userLng: userLng);
      return [...places, if (matches) poi];
    } on ApiException {
      if (matches) return [poi];
      rethrow;
    }
  }

  @override
  Future<List<RouteModel>> getRouteOptions({required double startLat,
      required double startLng, required String destinationId}) async {
    final campus = _campusApi;
    if (destinationId != _id && campus != null) {
      return campus.getRouteOptions(startLat: startLat, startLng: startLng,
          destinationId: destinationId);
    }
    return [await getRoute(startLat: startLat, startLng: startLng,
        destinationId: destinationId)];
  }

  @override
  Future<RouteModel> getRoute({required double startLat,
      required double startLng, required String destinationId}) async {
    if (destinationId != _id) {
      final campus = _campusApi;
      if (campus == null) throw StateError('Unknown test destination.');
      return campus.getRoute(startLat: startLat, startLng: startLng,
          destinationId: destinationId);
    }
    final start = LatLng(startLat, startLng);
    final longitudeScale = math.cos(startLat * math.pi / 180);
    var offset = double.infinity;
    var snapped = _waypoints.first;
    var segment = 0;
    for (var i = 0; i < _waypoints.length - 1; i++) {
      final a = _waypoints[i], b = _waypoints[i + 1];
      final x = (b.longitude - a.longitude) * longitudeScale;
      final y = b.latitude - a.latitude;
      final lengthSquared = x * x + y * y;
      final t = lengthSquared == 0 ? 0.0 :
          (((startLng - a.longitude) * longitudeScale * x + (startLat - a.latitude) * y) /
              lengthSquared).clamp(0.0, 1.0);
      final point = t == 0 ? a : t == 1 ? b : LatLng(
          a.latitude + (b.latitude - a.latitude) * t,
          a.longitude + (b.longitude - a.longitude) * t);
      final distance = _distance(start, point);
      if (distance < offset) {
        offset = distance;
        snapped = point;
        segment = i;
      }
    }
    if (offset > 25) throw StateError('Move closer to the drawn ${isHome ? 'Home path' : 'test path'}.');

    final hasApproach = offset > .1;
    final points = <LatLng>[if (hasApproach) start, snapped];
    for (final point in _waypoints.skip(segment + 1)) {
      if (point != points.last) points.add(point);
    }
    var length = 0.0;
    final instructions = <String>[];
    for (var i = 1; i < points.length; i++) {
      final distance = _distance(points[i - 1], points[i]);
      length += distance;
      instructions.add(hasApproach && i == 1
          ? 'Approach the marked path.'
          : 'Follow the drawn path for ${distance.round()} m.');
    }
    instructions.add('Arrive at $_name.');
    return RouteModel(
        destinationId: _id,
        routeLabel: isHome ? 'Home path' : 'Private test route',
        totalDistanceMeters: length,
        estimatedWalkTimeMinutes: length / 80,
        waypoints: points,
        hasApproach: hasApproach,
        arrivalRadiusMeters: isHome ? 1.5 : 5,
        turnInstructions: instructions);
  }

  @override
  Future<RouteModel> reroute({required double currentLat,
      required double currentLng, required String destinationId, String? routeKey}) {
    final campus = _campusApi;
    if (destinationId != _id && campus != null) {
      return campus.reroute(currentLat: currentLat, currentLng: currentLng,
          destinationId: destinationId, routeKey: routeKey);
    }
    return getRoute(startLat: currentLat, startLng: currentLng, destinationId: destinationId);
  }
}
