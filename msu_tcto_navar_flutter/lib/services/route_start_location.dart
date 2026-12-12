import 'dart:async';

import 'package:geolocator/geolocator.dart';

bool _usable(Position position) {
  final age = DateTime.now().difference(position.timestamp);
  return !age.isNegative &&
      age <= const Duration(seconds: 15) &&
      position.accuracy.isFinite &&
      position.accuracy > 0 &&
      position.accuracy <= 15;
}

Future<Position> getRouteStartLocation() async {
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

  Position? cached;
  try {
    cached = await Geolocator.getLastKnownPosition()
        .timeout(const Duration(seconds: 1), onTimeout: () => null);
  } catch (_) {
    // Not all platforms supply a cached position. Listen for a live fix instead.
  }
  if (cached != null && _usable(cached)) return cached;

  return Geolocator.getPositionStream(
          locationSettings:
              const LocationSettings(accuracy: LocationAccuracy.high))
      .where(_usable)
      .timeout(const Duration(seconds: 20), onTimeout: (sink) {
    sink.addError(
        TimeoutException('GPS is still weak. Move outdoors and try again.'));
  }).first;
}
