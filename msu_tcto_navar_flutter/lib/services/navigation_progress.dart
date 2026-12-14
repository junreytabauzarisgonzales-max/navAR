import 'package:latlong2/latlong.dart';
import '../models/route_model.dart';

class NavigationProgress {
  NavigationProgress(this.route);
  final RouteModel route;
  int nextWaypoint = 1;
  double remainingMeters = 0;
  double bearing = 0;
  bool arrived = false;
  final Distance _distance = const Distance(roundResult: false);
  static const waypointRadiusMeters = 3.0;
  static const arrivalRadiusMeters = 5.0;
  LatLng? get nextPoint => route.waypoints.isEmpty
      ? null
      : route.waypoints[nextWaypoint.clamp(0, route.waypoints.length - 1)];
  LatLng? get segmentStart => nextWaypoint > 0 && route.waypoints.length > 1
      ? route.waypoints[nextWaypoint - 1]
      : null;
  LatLng? get followingPoint => nextWaypoint + 1 < route.waypoints.length
      ? route.waypoints[nextWaypoint + 1]
      : null;

  void update(LatLng position, double accuracy) {
    final points = route.waypoints;
    if (points.isEmpty) return;
    if (points.length == 1) nextWaypoint = 0;
    while (nextWaypoint < points.length - 1 &&
        _distance(position, points[nextWaypoint]) <=
            waypointRadiusMeters + 0.0001 &&
        accuracy.isFinite &&
        accuracy > 0 &&
        accuracy <= 10) {
      nextWaypoint++;
    }
    remainingMeters = _distance(position, points[nextWaypoint]);
    for (var i = nextWaypoint; i < points.length - 1; i++) {
      remainingMeters += _distance(points[i], points[i + 1]);
    }
    bearing = _distance.bearing(position, points[nextWaypoint]);
    arrived = nextWaypoint == points.length - 1 &&
        _distance(position, points.last) <= arrivalRadiusMeters + 0.0001 &&
        accuracy.isFinite &&
        accuracy > 0 &&
        accuracy <= 10;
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
