import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:msu_tcto_navar_flutter/services/ar_guidance_math.dart';

void main() {
  const distance = Distance(roundResult: false);
  const start = LatLng(5.039, 119.744);

  test('a long segment gets four hover cues centered on the walkway', () {
    final corner = distance.offset(start, 120, 0);
    final onRoute = distance.offset(start, 30, 0);
    final user = distance.offset(onRoute, 3, 90);
    final trail = nearbyRouteChevrons(user, start, corner);
    expect(trail, hasLength(4));
    for (var i = 0; i < trail.length; i++) {
      final arrow = trail[i];
      expect(arrow.position.longitude, closeTo(start.longitude, 1e-8));
      expect(distance(onRoute, arrow.position), closeTo(2.5 + i * 2, .05));
      expect(arrow.bearing, closeTo(0, .01));
    }
    expect(nearbyRouteChevrons(distance.offset(onRoute, 12, 90), start, corner),
        isEmpty);
  });

  test('the trail shortens before a turn and rotates onto the next segment', () {
    final corner = distance.offset(start, 20, 0);
    final end = distance.offset(corner, 30, 90);
    final beforeCorner = distance.offset(start, 16, 0);
    final incoming = nearbyRouteChevrons(beforeCorner, start, corner,
        followingPoint: end).last;
    expect(incoming.position.latitude, lessThan(corner.latitude));
    expect(incoming.position.longitude, closeTo(corner.longitude, 1e-8));
    expect(incoming.bearing, closeTo(0, .01));
    expect(incoming.atTurn, isTrue);
    final justBefore = distance.offset(corner, 1, 180);
    final lastCue = nearbyRouteChevrons(justBefore, start, corner).single;
    expect(distance(lastCue.position, corner), closeTo(.45, .05));
    final outgoing = nearbyRouteChevrons(corner, corner, end);
    expect(outgoing, hasLength(4));
    expect(outgoing.first.bearing, closeTo(90, .01));
    expect(nearbyRouteChevrons(corner, corner, corner), isEmpty);
    expect(nearbyRouteChevrons(corner, null, end), isEmpty);
  });

  test('GPS movement does not move markers that are still ahead', () {
    final end = distance.offset(start, 30, 0);
    final first = nearbyRouteChevrons(start, start, end);
    final next = nearbyRouteChevrons(distance.offset(start, 2, 0), start, end);
    expect(next.take(3).map((arrow) => arrow.position),
        first.skip(1).map((arrow) => arrow.position));
  });

  test('the visible trail continues around a corner on mapped legs only', () {
    final corner = distance.offset(start, 8, 0);
    final end = distance.offset(corner, 16, 90);
    final cues = nearbyRouteChevrons(start, start, corner,
        followingPoint: end, ahead: [end]);
    final turn = cues.singleWhere((cue) => cue.atTurn);
    expect(distance(corner, turn.position), closeTo(.45, .05));
    final outward = cues.where((cue) => (cue.bearing - 90).abs() < .01);
    expect(outward, isNotEmpty);
    for (final cue in outward) {
      expect(cue.position.latitude, closeTo(corner.latitude, 1e-8));
      expect(cue.position.longitude, greaterThan(corner.longitude));
      expect(8 + distance(corner, cue.position), lessThanOrEqualTo(18.01));
    }
    expect(nearbyRouteChevrons(corner, start, corner, ahead: [end]), isNotEmpty);
  });

  test('short walkways produce anchored chevrons in either travel direction', () {
    final end = distance.offset(start, 6.4, 0);
    final outbound = nearbyRouteChevrons(start, start, end);
    final inbound = nearbyRouteChevrons(end, end, start);
    expect(outbound, isNotEmpty);
    expect(inbound, isNotEmpty);
    expect(outbound.first.bearing, closeTo(0, .01));
    expect(inbound.first.bearing, closeTo(180, .01));
  });
  test('Relative yaw and yaw SLERP cross north by the shortest arc', () {
    expect(relativeYaw(5, 355), 10);
    expect(relativeYaw(355, 5), 350);
    expect(slerpYaw(350, 10, .5), closeTo(0, .001));
    expect(slerpYaw(10, 350, .5), closeTo(0, .001));
  });
  test('Ground arrows stop at the next node instead of cutting a corner', () {
    const start = LatLng(5, 119);
    const corner = LatLng(5.0001, 119);
    final arrows = sampleImmediateSegment(start, corner);
    expect(arrows, isNotEmpty);
    expect(arrows.every((a) => a.position.longitude == 119), isTrue);
    expect(arrows.every((a) => a.position.latitude < corner.latitude), isTrue);
    expect(arrows.every((a) => a.bearing == 0), isTrue);
    final longSegment = sampleImmediateSegment(start, const LatLng(5.01, 119));
    expect(const Distance(roundResult: false)(start, longSegment.last.position),
        lessThan(25));
  });
}
