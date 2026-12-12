import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:msu_tcto_navar_flutter/services/route_start_location.dart';

class TestLocation extends GeolocatorPlatform {
  TestLocation(this.cached);

  final Position? cached;
  final samples = StreamController<Position>();
  bool requestedLive = false;

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;

  @override
  Future<Position?> getLastKnownPosition(
          {bool forceLocationManager = false}) async =>
      cached;

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    requestedLive = true;
    return samples.stream;
  }
}

Position fix({required double accuracy, Duration age = Duration.zero}) =>
    Position(
        latitude: 5.04,
        longitude: 119.74,
        timestamp: DateTime.now().subtract(age),
        accuracy: accuracy,
        altitude: 0,
        altitudeAccuracy: 0,
        heading: 0,
        headingAccuracy: 0,
        speed: 0,
        speedAccuracy: 0);

void main() {
  late GeolocatorPlatform original;
  setUp(() => original = GeolocatorPlatform.instance);
  tearDown(() => GeolocatorPlatform.instance = original);

  test('a fresh accurate cached fix starts routing immediately', () async {
    final cached = fix(accuracy: 5);
    final location = TestLocation(cached);
    GeolocatorPlatform.instance = location;

    final result = await getRouteStartLocation()
        .timeout(const Duration(seconds: 2));

    expect(result, same(cached));
    expect(location.requestedLive, isFalse);
    unawaited(location.samples.close());
  });

  test('ignores stale or weak fixes and uses the first good live fix', () async {
    final location =
        TestLocation(fix(accuracy: 5, age: const Duration(minutes: 1)));
    GeolocatorPlatform.instance = location;

    final result = getRouteStartLocation();
    location.samples.add(fix(accuracy: 30));
    final good = fix(accuracy: 12);
    location.samples.add(good);

    expect(await result.timeout(const Duration(seconds: 2)), same(good));
    expect(location.samples.hasListener, isFalse);
    await location.samples.close();
  });
}
