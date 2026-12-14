import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:msu_tcto_navar_flutter/models/poi_model.dart';
import 'package:msu_tcto_navar_flutter/models/route_model.dart';
import 'package:msu_tcto_navar_flutter/services/api_service.dart';
import 'package:msu_tcto_navar_flutter/screens/ar_nav_screen.dart';
import 'package:msu_tcto_navar_flutter/screens/destination_grid_screen.dart';
import 'package:msu_tcto_navar_flutter/screens/destination_details_screen.dart';
import 'gallery_test.dart' show pois;
import 'route_start_location_test.dart' show TestLocation, fix;
import 'package:msu_tcto_navar_flutter/services/destination_catalog.dart';

class GridApi extends ApiService {
  String? category, search;
  String? routedDestination;
  Future<void>? waitForRoutes;

  @override
  Future<List<RouteModel>> getRouteOptions({required double startLat,
      required double startLng, required String destinationId}) async {
    routedDestination = destinationId;
    await waitForRoutes;
    final start = LatLng(startLat, startLng);
    return [
      RouteModel(destinationId: destinationId, totalDistanceMeters: 274,
          routeLabel: 'Via the gymnasium', estimatedWalkTimeMinutes: 3.4,
          waypoints: [start, const LatLng(5.0406, 119.744), const LatLng(5.04, 119.744)],
          turnInstructions: const []),
      RouteModel(destinationId: destinationId, totalDistanceMeters: 194,
          routeLabel: 'Via the College of Arts and Sciences', estimatedWalkTimeMinutes: 2.4,
          waypoints: [start, const LatLng(5.0395, 119.744), const LatLng(5.04, 119.744)],
          turnInstructions: const []),
    ];
  }
  @override
  Future<List<Poi>> getPois(
      {String? category,
      String? search,
      String? zone,
      double? userLat,
      double? userLng}) async {
    this.category = category;
    this.search = search;
    return pois
        .where((p) =>
            search == null ||
            p.name.toLowerCase().contains(search.toLowerCase()))
        .toList();
  }
}

void main() {
  testWidgets('Office details display the floor and indoor directions from the API',
      (tester) async {
    final poi = Poi.fromJson({
      'id': 'poi_02',
      'name': 'Office of the Vice Chancellor',
      'building': 'CASS Building',
      'category': 'Administrative Offices',
      'floor': 'Ground Floor',
      'indoor_directions': 'Left corner',
      'zone': 'Main Campus Zone',
      'coordinates': {'lat': 5.03936141, 'lng': 119.74383493},
    });
    await tester.pumpWidget(MaterialApp(
        home: DestinationDetailsScreen(poi: poi, api: GridApi())));
    expect(find.text('CASS Building'), findsOneWidget);
    expect(find.text('Ground Floor'), findsOneWidget);
    expect(find.text('Left corner'), findsOneWidget);
  });

  test(
      'All includes each building and every office without losing shared-building offices',
      () {
    final all = destinationEntries(pois, 'All');
    expect(all, hasLength(3));
    expect(all.where((e) => e.isBuilding), hasLength(1));
    expect(
        all.where((e) => !e.isBuilding).map((e) => e.poi.id), ['one', 'two']);
    final buildings = destinationEntries(pois, 'Buildings');
    expect(buildings.single.title, 'Academic Complex');
    expect(buildings.single.offices!.map((p) => p.id), ['one', 'two']);
    expect(destinationEntries(pois, 'Offices'), hasLength(2));
  });
  testWidgets(
      'Start Navigation opens guidance before routing finishes and still offers alternatives',
      (tester) async {
    final pending = Completer<void>();
    final api = GridApi()..waitForRoutes = pending.future;
    final platform = GeolocatorPlatform.instance;
    final location = TestLocation(null);
    GeolocatorPlatform.instance = location;
    addTearDown(() => GeolocatorPlatform.instance = platform);
    final messenger = tester.binding.defaultBinaryMessenger;
    const arAvailability = MethodChannel('msutcto/campus_ar/availability');
    messenger.setMockMethodCallHandler(arAvailability, (_) async => 'unsupported');
    addTearDown(() => messenger.setMockMethodCallHandler(arAvailability, null));
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: DestinationGridScreen(apiService: api)));
    await tester.pumpAndSettle();
    await tester.tap(find.text(pois.first.name));
    await tester.pumpAndSettle();
    expect(find.text('Destination details'), findsOneWidget);
    expect(api.routedDestination, isNull);
    final start = find.text('Start Navigation');
    await tester.tap(start);
    await tester.pumpAndSettle();
    expect(find.byType(ArNavScreen), findsOneWidget);
    expect(find.text('Waiting for your location…'), findsOneWidget);
    expect(api.routedDestination, isNull);
    expect(location.requestedLive, isTrue);
    location.samples.add(fix(accuracy: 5));
    await tester.pump();
    await tester.pump();
    expect(find.text('Finding walking routes…'), findsOneWidget);
    expect(find.text('Direction to destination only. Stay on pedestrian paths.'), findsOneWidget);
    pending.complete();
    await tester.pumpAndSettle();
    expect(api.routedDestination, pois.first.id);
    await tester.tap(find.text('Route options'));
    await tester.pumpAndSettle();
    expect(find.text('194 m · Shortest'), findsOneWidget);
    expect(tester.widget<ListTile>(find.widgetWithText(ListTile, 'Via the College of Arts and Sciences')).selected, isTrue);
    await tester.tap(find.text('Via the gymnasium'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Route options'));
    await tester.pumpAndSettle();
    expect(tester.widget<ListTile>(find.widgetWithText(ListTile, 'Via the gymnasium')).selected, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'Buildings lists office-backed buildings and opens all their offices',
      (tester) async {
    final api = GridApi();
    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester
        .pumpWidget(MaterialApp(home: DestinationGridScreen(apiService: api)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buildings'));
    await tester.pumpAndSettle();
    expect(api.category, 'Buildings');
    expect(find.text('1 destination'), findsOneWidget);
    await tester.tap(find.text('Academic Complex'));
    await tester.pumpAndSettle();
    expect(find.text(pois.first.name), findsOneWidget);
    expect(find.text(pois.last.name), findsOneWidget);
    expect(find.text('3rd Floor'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });
  testWidgets(
      'Destination picker searches, filters categories and falls back for photos',
      (tester) async {
    final api = GridApi();
    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester
        .pumpWidget(MaterialApp(home: DestinationGridScreen(apiService: api)));
    await tester.pumpAndSettle();
    expect(find.byType(GridView), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNWidgets(5));
    await tester.tap(find.text('Offices'));
    await tester.pumpAndSettle();
    expect(api.category, 'Offices');
    await tester.enterText(find.byType(TextField), 'no such landmark');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(api.search, 'no such landmark');
    expect(find.text('No matching landmarks'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });
}
