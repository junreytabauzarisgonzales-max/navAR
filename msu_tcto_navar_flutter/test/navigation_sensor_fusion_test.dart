import 'package:flutter_compass/flutter_compass.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:msu_tcto_navar_flutter/services/navigation_sensor_fusion.dart';

void main() {
  final start = DateTime.utc(2026);

  Position sample(int second, double north,
          {double accuracy = 5, double speed = 0}) =>
      Position(
        latitude: 5.039 + north / 111195,
        longitude: 119.744,
        timestamp: start.add(Duration(seconds: second)),
        accuracy: accuracy,
        altitude: 0,
        altitudeAccuracy: 0,
        heading: 0,
        headingAccuracy: 0,
        speed: speed,
        speedAccuracy: .2,
      );

  test('stationary GPS jitter shrinks and poor samples keep their quality', () {
    final fusion = NavigationSensorFusion();
    final first = fusion.updatePosition(sample(0, 0))!;
    for (var i = 1; i <= 12; i++) {
      final result = fusion.updatePosition(sample(i, i.isEven ? 5 : -5))!;
      expect((result.latitude - first.latitude).abs() * 111195, lessThan(3));
    }
    final bad = sample(13, 70, accuracy: 100);
    final filtered = fusion.updatePosition(bad)!;
    expect((filtered.latitude - first.latitude).abs() * 111195, lessThan(3));
    expect(filtered.timestamp, bad.timestamp);
    expect(filtered.accuracy, bad.accuracy);
    expect(fusion.updatePosition(sample(12, 5)), isNull);
    final fresh = sample(30, 25);
    expect(fusion.updatePosition(fresh)!.latitude, fresh.latitude);
  });

  test('filtered location follows a sustained walk without accumulating lag', () {
    final fusion = NavigationSensorFusion();
    final origin = fusion.updatePosition(sample(0, 0))!;
    for (var i = 1; i <= 19; i++) {
      fusion.updatePosition(sample(i, 1.4 * i, speed: 1.4));
    }
    final result = fusion.updatePosition(sample(20, 28, speed: 1.4))!;
    expect((result.latitude - origin.latitude) * 111195, closeTo(28, 2));
  });

  test('heading crosses north smoothly, reacts to turns and recovers from gaps', () {
    final fusion = NavigationSensorFusion();
    double? update(double yaw, int ms, {double accuracy = 10}) =>
        fusion.updateHeading(CompassEvent.fromList([180, yaw, accuracy]),
            start.add(Duration(milliseconds: ms)));
    expect(update(359, 0), 359);
    final acrossNorth = update(1, 100)!;
    expect(acrossNorth < 1 || acrossNorth > 359, isTrue);
    expect(update(90, 200)!, greaterThan(60));
    expect(update(90, 300, accuracy: -1), isNull);
    expect(update(195, 6000), 195);
  });
}
