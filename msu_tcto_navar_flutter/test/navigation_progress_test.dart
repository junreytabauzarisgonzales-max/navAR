import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:msu_tcto_navar_flutter/models/route_model.dart';
import 'package:msu_tcto_navar_flutter/services/navigation_progress.dart';

void main() {
  test(
      'Advance only inside 3 m with an accurate fix; preserve next node outside it',
      () {
    final progress = NavigationProgress(const RouteModel(
        destinationId: 'dest',
        totalDistanceMeters: 222,
        estimatedWalkTimeMinutes: 2.8,
        waypoints: [LatLng(5, 119), LatLng(5.001, 119), LatLng(5.001, 119.001)],
        turnInstructions: ['North', 'East']));
    const distance = Distance();
    const corner = LatLng(5.001, 119);
    progress.update(distance.offset(corner, 6, 180), 3);
    expect(progress.nextWaypoint, 1);
    progress.update(distance.offset(corner, 3.1, 180), 3);
    expect(progress.nextWaypoint, 1);
    progress.update(distance.offset(corner, 3, 180), 0);
    expect(progress.nextWaypoint, 1);
    progress.update(distance.offset(corner, 3, 180), 25);
    expect(progress.nextWaypoint, 1);
    progress.update(distance.offset(corner, 3, 180), 3);
    expect(progress.nextWaypoint, 2);
    expect(progress.nextPoint, const LatLng(5.001, 119.001));
  });
  test('Progress advances at waypoints and requires accurate GPS for arrival',
      () {
    final progress = NavigationProgress(const RouteModel(
        destinationId: 'dest',
        totalDistanceMeters: 222,
        estimatedWalkTimeMinutes: 2.8,
        waypoints: [LatLng(5, 119), LatLng(5.001, 119), LatLng(5.001, 119.001)],
        turnInstructions: ['Head North', 'Head East', 'Arrive']));
    progress.update(const LatLng(5, 119), 5);
    expect(progress.instruction, 'Head North');
    final initial = progress.remainingMeters;
    progress.update(const LatLng(5.001, 119), 5);
    expect(progress.instruction, 'Head East');
    expect(progress.remainingMeters, lessThan(initial));
    progress.update(const LatLng(5.001, 119.001), 50);
    expect(progress.arrived, isFalse);
    progress.update(const LatLng(5.001, 119.001), 5);
    expect(progress.arrived, isTrue);
  });
  test('Arrival uses five meters while intermediate advancement uses three',
      () {
    const target = LatLng(5.001, 119);
    const distance = Distance(roundResult: false);
    final progress = NavigationProgress(const RouteModel(
        destinationId: 'dest',
        totalDistanceMeters: 111,
        estimatedWalkTimeMinutes: 1.4,
        waypoints: [LatLng(5, 119), target],
        turnInstructions: ['North', 'Arrive']));
    progress.update(distance.offset(target, 5.1, 180), 3);
    expect(progress.arrived, isFalse);
    progress.update(distance.offset(target, 4.9, 180), 3);
    expect(progress.arrived, isTrue);
    progress.update(target, double.nan);
    expect(progress.arrived, isFalse);
  });

  test('AR uses the mapped line before reaching the end of the approach', () {
    const entry = LatLng(5, 119);
    const distance = Distance(roundResult: false);
    final user = distance.offset(entry, 10, 270);
    final end = distance.offset(entry, 50, 0);
    final progress = NavigationProgress(RouteModel(
        destinationId: 'dest', totalDistanceMeters: 60,
        estimatedWalkTimeMinutes: .75, waypoints: [user, entry, end],
        hasApproach: true, turnInstructions: const []));
    progress.update(user, 12);
    expect(progress.nextWaypoint, 1);
    expect(progress.arWaypoint, 2);
    expect(distance(progress.walkwayMatch!.position, entry), lessThan(.05));
  });

  test('a missed waypoint does not hide AR cues after walking around a bend', () {
    const distance = Distance(roundResult: false);
    const start = LatLng(5, 119);
    final bend = distance.offset(start, 20, 0);
    final end = distance.offset(bend, 30, 90);
    final progress = NavigationProgress(RouteModel(
        destinationId: 'dest', totalDistanceMeters: 50,
        estimatedWalkTimeMinutes: .625, waypoints: [start, bend, end],
        turnInstructions: const []));
    progress.update(start, 4);
    progress.update(distance.offset(bend, 8, 90), 12);
    expect(progress.nextWaypoint, 2);
    expect(progress.arWaypoint, 2);
  });
}
