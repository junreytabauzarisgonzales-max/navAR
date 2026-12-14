import 'dart:async';

import 'package:geolocator/geolocator.dart';

bool isFreshLocation(Position position, {DateTime? now}) {
  final age = (now ?? DateTime.now()).difference(position.timestamp);
  return age >= const Duration(seconds: -5) &&
      age <= const Duration(seconds: 15) &&
      position.accuracy.isFinite &&
      position.accuracy > 0;
}

bool isUsableRoutePosition(Position position) =>
    isFreshLocation(position) && position.accuracy <= 15;

/// A less precise fix can still give a useful bearing to a distant waypoint.
/// Do not point at a nearby target that could be on either side of the fix.
bool canShowDirection(Position position, double distanceMeters) =>
    isFreshLocation(position) &&
    (position.accuracy <= 15 ||
        (position.accuracy <= 50 && distanceMeters > position.accuracy * 2));

Future<void> ensureRouteLocationPermission() async {
  if (!await Geolocator.isLocationServiceEnabled()) {
    throw StateError('Enable location services and try again.');
  }
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) {
    permission = await Geolocator.requestPermission();
  }
  if (permission == LocationPermission.denied ||
      permission == LocationPermission.deniedForever) {
    throw StateError('Allow precise location access in Settings and try again.');
  }
}

Future<Position?> cachedRouteStartLocation({bool allowApproximate = false}) async {
  try {
    final cached = await Geolocator.getLastKnownPosition()
        .timeout(const Duration(seconds: 1), onTimeout: () => null);
    return cached != null && isFreshLocation(cached) &&
            cached.accuracy <= (allowApproximate ? 50 : 15)
        ? cached
        : null;
  } catch (_) {
    // Not all platforms supply a cached position. Listen for a live fix instead.
    return null;
  }
}

Future<Position> getRouteStartLocation() async {
  await ensureRouteLocationPermission();
  final cached = await cachedRouteStartLocation();
  if (cached != null) return cached;

  return Geolocator.getPositionStream(
          locationSettings:
              const LocationSettings(accuracy: LocationAccuracy.high))
      .where(isUsableRoutePosition)
      .timeout(const Duration(seconds: 20), onTimeout: (sink) {
    sink.addError(
        TimeoutException('GPS is still weak. Move outdoors and try again.'));
  }).first;
}
