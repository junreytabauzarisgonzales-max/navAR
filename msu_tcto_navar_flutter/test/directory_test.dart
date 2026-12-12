import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:msu_tcto_navar_flutter/models/poi_model.dart';
import 'package:msu_tcto_navar_flutter/screens/map_screen.dart';
import 'package:msu_tcto_navar_flutter/services/api_service.dart';
import 'gallery_test.dart' show pois;

class GalleryApi extends ApiService {
  @override
  Future<List<Poi>> getPois(
          {String? search,
          String? category,
          String? zone,
          double? userLat,
          double? userLng}) async =>
      pois;
}

void main() {
  testWidgets('Directory explains a connection failure and retries',
      (tester) async {
    final dio = Dio(BaseOptions(baseUrl: 'http://localhost:8000/api/v1/'));
    var requests = 0;
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      requests++;
      if (requests == 1) {
        handler.reject(DioException.connectionTimeout(
          timeout: const Duration(seconds: 10),
          requestOptions: options,
        ));
      } else {
        handler.resolve(Response<List<dynamic>>(
          requestOptions: options,
          data: [],
          statusCode: 200,
        ));
      }
    }));
    addTearDown(dio.close);

    await tester.pumpWidget(
        MaterialApp(home: MapScreen(apiService: ApiService(dio: dio))));
    await tester.pumpAndSettle();
    expect(find.textContaining('Can’t reach the NavAR server'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(requests, 2);
    expect(find.text('Try again'), findsNothing);
  });

  testWidgets('Directory search and zone filters narrow the gallery',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 900));
    await tester
        .pumpWidget(MaterialApp(home: MapScreen(apiService: GalleryApi())));
    await tester.pumpAndSettle();
    expect(find.text('2 destinations to discover'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Computer');
    await tester.pumpAndSettle();
    expect(find.text('1 destination to discover'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '');
    await tester.ensureVisible(find.text('Fisheries'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fisheries'));
    await tester.pumpAndSettle();
    expect(find.text('1 destination to discover'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Computer');
    await tester.pumpAndSettle();
    expect(find.text('No destinations found'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });
}
