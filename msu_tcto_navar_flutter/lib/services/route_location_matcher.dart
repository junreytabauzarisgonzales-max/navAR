import 'dart:math' as math;
import 'package:latlong2/latlong.dart';

class RouteLocationMatch {
  const RouteLocationMatch(
      {required this.position,
      required this.snapped,
      required this.offRoute,
      required this.reliable,
      required this.segmentIndex,
      required this.alongMeters,
      required this.distanceToRoute});
  final LatLng position;
  final bool snapped, offRoute, reliable;
  final int segmentIndex;
  final double alongMeters, distanceToRoute;
}

/// Campus-scale projection for display only. Arrival uses the actual GPS fix.
class RouteLocationMatcher {
  RouteLocationMatcher(this.points) {
    for (var i = 1; i < points.length; i++) {
      lengths.add(lengths.last + _distance(points[i - 1], points[i]));
    }
  }
  final List<LatLng> points;
  final List<double> lengths = [0];
  static const _distance = Distance(roundResult: false);
  bool _snapped = false;

  LatLng pointAt(double meters) {
    if (points.isEmpty) throw StateError('Route has no points');
    for (var i = 1; i < points.length; i++) {
      if (meters <= lengths[i]) {
        final length = lengths[i] - lengths[i - 1];
        final t = length == 0
            ? 0.0
            : ((meters - lengths[i - 1]) / length).clamp(0.0, 1.0);
        return LatLng(
            points[i - 1].latitude +
                (points[i].latitude - points[i - 1].latitude) * t,
            points[i - 1].longitude +
                (points[i].longitude - points[i - 1].longitude) * t);
      }
    }
    return points.last;
  }

  RouteLocationMatch match(LatLng gps, double accuracy, DateTime timestamp,
      {required DateTime now,
      int expectedSegment = 0,
      int firstSegment = 0,
      double segmentPreferenceMeters = 3,
      bool locationError = false}) {
    final age = now.difference(timestamp).inMilliseconds;
    final reliable = !locationError &&
        accuracy.isFinite &&
        accuracy > 0 &&
        accuracy <= 15 &&
        age <= 15000 &&
        age >= -5000;
    var nearest = gps;
    var distance = double.infinity;
    var along = 0.0;
    var chosenSegment = -1;
    for (var i = firstSegment; i < points.length - 1; i++) {
      final a = points[i], b = points[i + 1];
      final scale = math.cos(gps.latitude * math.pi / 180);
      final ax = (a.longitude - gps.longitude) * scale;
      final ay = a.latitude - gps.latitude;
      final dx = (b.longitude - a.longitude) * scale;
      final dy = b.latitude - a.latitude;
      final squared = dx * dx + dy * dy;
      final t =
          squared == 0 ? 0.0 : (-(ax * dx + ay * dy) / squared).clamp(0.0, 1.0);
      final projected = LatLng(a.latitude + (b.latitude - a.latitude) * t,
          a.longitude + (b.longitude - a.longitude) * t);
      final offset = _distance(gps, projected);
      // Prefer the current leg at crossings unless another is clearly nearer.
      if (offset < distance - segmentPreferenceMeters ||
          ((offset - distance).abs() <= segmentPreferenceMeters &&
              (i - expectedSegment).abs() <
                  (chosenSegment - expectedSegment).abs()) ||
          chosenSegment < 0) {
        nearest = projected;
        distance = offset;
        along = lengths[i] + (lengths[i + 1] - lengths[i]) * t;
        chosenSegment = i;
      }
    }
    if (points.length == 1) {
      nearest = points.first;
      distance = _distance(gps, nearest);
    }
    _snapped = reliable && distance <= (_snapped ? 18 : 12);
    return RouteLocationMatch(
        position: _snapped ? nearest : gps,
        snapped: _snapped,
        offRoute: reliable && distance.isFinite && distance > 25,
        reliable: reliable,
        segmentIndex: chosenSegment,
        alongMeters: along,
        distanceToRoute: distance);
  }
}
