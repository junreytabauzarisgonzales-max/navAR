import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:msu_tcto_navar_flutter/services/api_service.dart';
import 'package:msu_tcto_navar_flutter/services/local_ar_test_api.dart';
import 'package:msu_tcto_navar_flutter/services/navigation_progress.dart';

void main() {
  const start = LatLng(5, 119);
  const bend = LatLng(5.00005, 119);
  const destination = LatLng(5.00005, 119.00003);
  final api = LocalArTestApi([start, bend, destination]);

  test('Home is searchable and a short path does not arrive at its midpoint', () async {
    const distance = Distance(roundResult: false);
    final end = distance.offset(start, 6.4, 0);
    final home = LocalArTestApi([start, end], isHome: true);
    final poi = (await home.getPois(search: 'home')).single;
    expect(poi.name, 'Home');
    expect(home.useOnlineMapTilesFor(poi.id), isFalse);
    final middle = distance.offset(start, 3.2, 0);
    final route = await home.getRoute(startLat: middle.latitude,
        startLng: middle.longitude, destinationId: poi.id);
    final progress = NavigationProgress(route)..update(middle, 3);
    expect(progress.arrived, isFalse);
    expect(progress.arWaypoint, isNotNull);
    progress.update(end, 3);
    expect(progress.arrived, isTrue);
  });

  test('private GPS route preserves the drawn bend and destination pin', () async {
    final poi = (await api.getPois()).single;
    expect(poi.position, destination);
    expect(api.useOnlineMapTilesFor(poi.id), isFalse);
    final plan = (await api.getRouteOptions(startLat: start.latitude,
        startLng: start.longitude, destinationId: poi.id)).single;
    expect(plan.waypoints, [start, bend, destination]);
    expect(plan.hasApproach, isFalse);
  });

  test('rerouting on the second leg skips the first leg and keeps the pin', () async {
    final poi = (await api.getPois()).single;
    final route = await api.reroute(currentLat: 5.00005, currentLng: 119.00002,
        destinationId: poi.id);
    expect(route.waypoints, hasLength(2));
    expect(route.waypoints.first.longitude, closeTo(119.00002, 1e-9));
    expect(route.arrivalPoint, destination);
    await expectLater(api.reroute(currentLat: 6, currentLng: 119,
        destinationId: poi.id), throwsStateError);
  });

  test('combined catalog keeps campus routing online and the test route local',
      () async {
    final requests = <String>[];
    var offline = false;
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1/'));
    addTearDown(dio.close);
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      requests.add(options.path);
      if (offline) {
        handler.reject(DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
        ));
        return;
      }
      final data = switch (options.path) {
        'pois' => [
          {
            'id': 'campus_office',
            'name': 'Campus Office',
            'building': 'Hall',
            'floor': '',
            'category': 'Administrative Offices',
            'zone': 'Campus',
            'coordinates': {'lat': 5, 'lng': 118},
          },
        ],
        'route/options' => [
          {
            'destination_id': options.queryParameters['destination_id'],
            'total_distance_meters': 12,
            'estimated_walk_time_minutes': .15,
          },
        ],
        _ => throw StateError('Unexpected server call: ${options.path}'),
      };
      handler.resolve(Response(requestOptions: options, data: data));
    }));

    final combined = LocalArTestApi([start, bend, destination],
        campusApi: ApiService(dio: dio));
    final places = await combined.getPois();
    expect(places.map((p) => p.name), ['Campus Office', 'AR Test Destination']);
    final campus = places.first, test = places.last;
    expect(combined.useOnlineMapTilesFor(campus.id), isTrue);
    expect(combined.useOnlineMapTilesFor(test.id), isFalse);
    expect((await combined.getRouteOptions(startLat: 5, startLng: 118,
        destinationId: campus.id)).single.totalDistanceMeters, 12);
    expect((await combined.getRouteOptions(startLat: 5, startLng: 119,
        destinationId: test.id)).single.arrivalPoint, destination);
    expect(requests, ['pois', 'route/options']);

    offline = true;
    expect((await combined.getPois()).single.id, test.id);
    await expectLater(combined.getPois(category: 'Offices'),
        throwsA(isA<ApiException>()));
  });
}
