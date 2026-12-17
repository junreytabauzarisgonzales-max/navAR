import 'dart:math' as math;
import 'package:latlong2/latlong.dart';
import '../models/route_model.dart';
import 'route_location_matcher.dart';

class NavigationProgress {
  NavigationProgress(this.route);
  final RouteModel route;
  int nextWaypoint = 1;
  double remainingMeters = 0;
  double bearing = 0;
  bool arrived = false;
  RouteLocationMatch? walkwayMatch;
  int get _firstMappedPoint => route.hasApproach ? 1 : 0;
  late final _walkway = RouteLocationMatcher(
      route.waypoints.skip(_firstMappedPoint).toList(growable: false));
  int? get arWaypoint {
    final match = walkwayMatch;
    return match == null || !match.snapped || match.segmentIndex < 0
        ? null
        : _firstMappedPoint + match.segmentIndex + 1;
  }
  final Distance _distance = const Distance(roundResult: false);
  static const waypointRadiusMeters = 3.0;
  LatLng? get nextPoint => route.waypoints.isEmpty
      ? null
      : route.waypoints[nextWaypoint.clamp(0, route.waypoints.length - 1)];
  LatLng? get segmentStart => nextWaypoint > 0 && route.waypoints.length > 1
      ? route.waypoints[nextWaypoint - 1]
      : null;
  LatLng? get followingPoint => nextWaypoint + 1 < route.waypoints.length
      ? route.waypoints[nextWaypoint + 1]
      : null;

  void update(LatLng position, double accuracy, {DateTime? timestamp}) {
    final points = route.waypoints;
    if (points.isEmpty) return;
    if (points.length == 1) nextWaypoint = 0;
    final now = DateTime.now();
    final expected = math.max(0, nextWaypoint - 1 - _firstMappedPoint);
    final match = _walkway.match(position, accuracy, timestamp ?? now,
        now: now, expectedSegment: expected, firstSegment: expected,
        segmentPreferenceMeters: 1.0);
    walkwayMatch = match;
    if (match.reliable) {
      final matchedWaypoint = arWaypoint;
      // A fix past a bend can miss the old waypoint's arrival circle entirely.
      // Use the next mapped leg when the fix is close to it and clearly past
      // its start; do not skip a turn simply because its endpoint is nearby.
      if (matchedWaypoint != null && matchedWaypoint > nextWaypoint &&
          match.distanceToRoute <= 6 &&
          match.alongMeters - _walkway.lengths[match.segmentIndex] >= 1.5) {
        nextWaypoint = matchedWaypoint;
      }
      if (accuracy <= 10 && nextWaypoint < points.length - 1 &&
          _distance(position, points[nextWaypoint]) <= waypointRadiusMeters + 0.0001) {
        nextWaypoint++;
      }
    }
    remainingMeters = _distance(position, points[nextWaypoint]);
    for (var i = nextWaypoint; i < points.length - 1; i++) {
      remainingMeters += _distance(points[i], points[i + 1]);
    }
    bearing = _distance.bearing(position, points[nextWaypoint]);
    arrived = nextWaypoint == points.length - 1 &&
        _distance(position, points.last) <= route.arrivalRadiusMeters + 0.0001 &&
        match.reliable &&
        accuracy <= math.min(10, route.arrivalRadiusMeters * 2 + 2);
  }

  String get instruction {
    if (arrived) return 'You have arrived';
    if (route.turnInstructions.isEmpty) {
      return 'Continue toward your destination';
    }
    final index =
        (nextWaypoint - 1).clamp(0, route.turnInstructions.length - 1);
    return route.turnInstructions[index];
  }
}
