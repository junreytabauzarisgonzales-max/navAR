import 'dart:math' as math;

import 'package:flutter_compass/flutter_compass.dart';
import 'package:geolocator/geolocator.dart';
import 'package:vector_math/vector_math_64.dart' as vector;

import 'camera_heading.dart';
import 'kalman_filter.dart';

/// Filters coordinates and camera heading independently. GPS accuracy is in
/// meters, so the position update takes place on a local tangent plane.
class NavigationSensorFusion {
  final _north = KalmanFilter();
  final _east = KalmanFilter();
  final _yaw = KalmanFilter();
  Position? _origin;
  DateTime? _gpsAt, _goodFixAt, _headingAt;

  static const _metersPerDegree = 6371000 * math.pi / 180;
  static double _signedAngle(double degrees) => (degrees + 180) % 360 - 180;

  Position? updatePosition(Position sample) {
    final previousSample = _gpsAt;
    if (previousSample != null && !sample.timestamp.isAfter(previousSample)) {
      return null;
    }
    if (!sample.latitude.isFinite ||
        sample.latitude.abs() > 90 ||
        !sample.longitude.isFinite ||
        sample.longitude.abs() > 180) {
      return null;
    }
    _gpsAt = sample.timestamp;
    final lastGood = _goodFixAt;
    final elapsed = lastGood == null
        ? 0.0
        : sample.timestamp.difference(lastGood).inMilliseconds / 1000;
    if (sample.accuracy.isFinite && sample.accuracy > 0 && sample.accuracy <= 20) {
      if (_origin == null ||
          elapsed > 15 ||
          (sample.latitude - _origin!.latitude).abs() > .02 ||
          _signedAngle(sample.longitude - _origin!.longitude).abs() > .02) {
        _origin = sample;
        _north.reset();
        _east.reset();
      }
      final origin = _origin!;
      final sigma = math.max(2.0, sample.accuracy);
      final walking = sample.speed.isFinite &&
          sample.speed >= .65 &&
          (!sample.speedAccuracy.isFinite ||
              sample.speedAccuracy <= 0 ||
              sample.speed > sample.speedAccuracy);
      final process = (walking ? 20.0 : 2.0) * elapsed.clamp(.05, 5);
      _north.update((sample.latitude - origin.latitude) * _metersPerDegree,
          measurementVariance: sigma * sigma, processVariance: process);
      final longitudeScale = _longitudeScale(origin);
      _east.update(
          _signedAngle(sample.longitude - origin.longitude) * longitudeScale,
          measurementVariance: sigma * sigma, processVariance: process);
      _goodFixAt = sample.timestamp;
    }
    final origin = _origin;
    if (origin == null) return sample;
    // Keep the platform timestamp and reported accuracy. Smoothing must not
    // make a stale/poor measurement pass the screen's existing quality gates.
    return Position.fromMap({
      ...sample.toJson(),
      'latitude': (origin.latitude + _north.value! / _metersPerDegree)
          .clamp(-90.0, 90.0)
          .toDouble(),
      'longitude':
          _signedAngle(origin.longitude + _east.value! / _longitudeScale(origin)),
    });
  }

  double _longitudeScale(Position origin) => _metersPerDegree *
      math.max(.0001, math.cos(vector.radians(origin.latitude)));

  double? updateHeading(CompassEvent event, DateTime timestamp) {
    final heading = cameraHeadingFromEvent(event);
    if (heading == null) {
      return null;
    }
    final previous = _headingAt;
    final elapsed = previous == null
        ? 0.0
        : timestamp.difference(previous).inMilliseconds / 1000;
    if (elapsed >= 5) _yaw.reset();
    _headingAt = timestamp;
    final estimate = _yaw.value;
    // Unwrap the measurement around the estimate so 359° and 1° stay close.
    final delta = estimate == null ? 0.0 : _signedAngle(heading - estimate);
    final sigma = math.max(5.0, event.accuracy!);
    final process =
        (delta.abs() > 20 ? 3600.0 : 120.0) * elapsed.clamp(.02, .5);
    return _yaw.update(estimate == null ? heading : estimate + delta,
            measurementVariance: sigma * sigma, processVariance: process) %
        360;
  }

  void reset() {
    _origin = null;
    _gpsAt = null;
    _goodFixAt = null;
    _headingAt = null;
    _north.reset();
    _east.reset();
    _yaw.reset();
  }
}
