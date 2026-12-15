import 'dart:math' as math;
import 'package:latlong2/latlong.dart';

const arChevronCount = 4;

double relativeYaw(double target, double device) =>
    (target - device + 360) % 360;

/// SLERP on the unit yaw circle, taking the shortest arc across north.
double slerpYaw(double current, double target, double amount) {
  final delta = (target - current + 540) % 360 - 180;
  return (current + delta * amount.clamp(0, 1) + 360) % 360;
}

class GroundArrow {
  const GroundArrow(this.position, this.bearing,
      {this.opacity = 1, this.atTurn = false});
  final LatLng position;
  final double bearing;
  final double opacity;
  final bool atTurn;
  Map<String, double> toJson() => {
        'lat': position.latitude,
        'lng': position.longitude,
        'bearing': bearing,
        'opacity': opacity,
        'turn': atTurn ? 1 : 0,
      };
}

/// Place a short trail on the active walkway, with room for each chevron's tip
/// before the turn. Project GPS onto the segment to keep cues on the walkway.
List<GroundArrow> nearbyRouteChevrons(LatLng user, LatLng? start, LatLng? end,
    {LatLng? followingPoint, List<LatLng> ahead = const []}) {
  if (start == null || end == null || start == end) return const [];
  const distance = Distance(roundResult: false);
  final length = distance(start, end);
  final bearing = distance.bearing(start, end);
  final angle = (distance.bearing(start, user) - bearing) * math.pi / 180;
  final along = (distance(start, user) * math.cos(angle)).clamp(0.0, length);
  final projected = distance.offset(start, along, bearing);
  final remaining = length - along;
  if (remaining < .8 || distance(user, projected) > 8) return const [];
  final markers = _segmentChevrons(start, end, followingPoint,
      along: along, lookAhead: ahead.isEmpty ? 9 : 18, count: arChevronCount);
  // Keep the trail visible across the next bend without joining two legs
  // diagonally. Upcoming legs use the same fixed spacing as the active leg.
  var available = 18 - remaining;
  var previous = end;
  for (var i = 0; i < ahead.length && available > .8 && markers.length < 8; i++) {
    final next = ahead[i];
    markers.addAll(_segmentChevrons(previous, next,
        i + 1 < ahead.length ? ahead[i + 1] : null,
        along: 0, lookAhead: available, count: math.min(4, 8 - markers.length)));
    available -= distance(previous, next);
    previous = next;
  }
  return markers;
}

List<GroundArrow> _segmentChevrons(LatLng start, LatLng end, LatLng? followingPoint,
    {required double along, required double lookAhead, required int count}) {
  const distance = Distance(roundResult: false);
  final length = distance(start, end);
  if (length - along < .8) return [];
  final bearing = distance.bearing(start, end);
  final limit = length - .45;
  final outgoing = followingPoint != null && followingPoint != end
      ? distance.bearing(end, followingPoint)
      : bearing;
  final turn = ((outgoing - bearing + 540) % 360 - 180).abs() >= 35;
  // Fixed positions on the segment, not offsets from the latest GPS fix.
  // Reserve a fixed spot just before the bend for the amber marker.
  final markers = <GroundArrow>[];
  final first = math.max(0, ((along + 1 - 2.5) / 2).ceil());
  for (var i = first; markers.length < count; i++) {
    final at = 2.5 + i * 2;
    if (at > limit - (turn ? 1.25 : 0) || at > along + lookAhead) break;
    markers.add(GroundArrow(distance.offset(start, at, bearing), bearing % 360));
  }
  if ((markers.isEmpty || turn) && markers.length < count && limit <= along + lookAhead) {
    markers.add(GroundArrow(distance.offset(start, limit, bearing), bearing % 360,
        atTurn: turn));
  }
  return markers;
}

/// One outgoing arrow at each remaining intermediate route node.
/// The final coordinate is reserved for the location pin.
List<GroundArrow> waypointArrows(List<LatLng> remaining) {
  const distance = Distance(roundResult: false);
  return [
    for (var i = 0; i < remaining.length - 1; i++)
      if (distance(remaining[i], remaining[i + 1]) > .01)
        GroundArrow(remaining[i],
            (distance.bearing(remaining[i], remaining[i + 1]) + 360) % 360),
  ];
}

/// Sample ONLY the immediate walkway segment; never shortcut to the POI.
List<GroundArrow> sampleImmediateSegment(LatLng user, LatLng next,
    {double spacing = 1.8, double horizon = 25}) {
  const distance = Distance();
  final length = distance(user, next);
  if (length < .5) return const [];
  final bearing = distance.bearing(user, next);
  final result = <GroundArrow>[];
  for (double offset = math.min(1.5, length / 2);
      offset < math.min(length, horizon);
      offset += spacing) {
    result.add(GroundArrow(
        distance.offset(user, offset, bearing), (bearing + 360) % 360));
  }
  return result;
}

enum CameraDirection {
  forward('Forward'),
  right('Right'),
  behind('Behind you'),
  left('Left');

  const CameraDirection(this.label);
  final String label;
}

/// Relative to the camera, with a small dead band to prevent label flicker.
CameraDirection cameraDirection(double yaw, {CameraDirection? previous}) {
  final signed = (yaw + 540) % 360 - 180;
  final angle = signed.abs();
  if (previous == CameraDirection.forward && angle < 40) return previous!;
  if (previous == CameraDirection.behind && angle > 140) return previous!;
  if (previous == CameraDirection.right && signed >= 30 && signed <= 150) {
    return previous!;
  }
  if (previous == CameraDirection.left && signed <= -30 && signed >= -150) {
    return previous!;
  }
  if (angle <= 35) return CameraDirection.forward;
  if (angle >= 145) return CameraDirection.behind;
  return signed > 0 ? CameraDirection.right : CameraDirection.left;
}
