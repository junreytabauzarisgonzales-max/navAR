/// A scalar random-walk Kalman filter. Supply both variances in the same
/// squared units as the measurement (meters or degrees, depending on the axis).
class KalmanFilter {
  double? _value;
  double _variance = 0;
  double? get value => _value;

  double update(double measurement,
      {required double measurementVariance, required double processVariance}) {
    final prior = _value;
    if (prior == null) {
      _variance = measurementVariance;
      return _value = measurement;
    }
    final predicted = _variance + processVariance;
    final gain = predicted / (predicted + measurementVariance);
    _variance = (1 - gain) * predicted;
    return _value = prior + gain * (measurement - prior);
  }

  void reset() => _value = null;
}
