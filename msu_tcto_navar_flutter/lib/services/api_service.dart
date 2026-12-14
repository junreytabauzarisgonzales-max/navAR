import 'package:dio/dio.dart';

import '../core/config/app_config.dart';
import '../models/poi_model.dart';
import '../models/route_model.dart';

class ApiService {
  ApiService({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl:
                    '${AppConfig.apiBaseUrl.replaceFirst(RegExp(r'/+$'), '')}/',
                connectTimeout: const Duration(seconds: 10),
                receiveTimeout: const Duration(seconds: 20),
              ),
            );

  final Dio _dio;

  Dio get client => _dio;
  bool useOnlineMapTilesFor(String destinationId) => true;
  Poi? get pinnedDestination => null;

  Future<List<Poi>> getPois({
    String? search,
    String? category,
    String? zone,
    double? userLat,
    double? userLng,
  }) async {
    try {
      final response = await _dio.get<List<dynamic>>(
        'pois',
        queryParameters: {
          if (search != null && search.trim().isNotEmpty)
            'search': search.trim(),
          if (category != null && category != 'All') 'category': category,
          if (zone != null && zone != 'All') 'zone': zone,
          if (userLat != null && userLng != null) ...{
            'user_lat': userLat,
            'user_lng': userLng,
          },
        },
      );
      final data = response.data ?? const [];

      return data
          .cast<Map<String, dynamic>>()
          .map(Poi.fromJson)
          .toList(growable: false);
    } on DioException catch (error) {
      throw ApiException('Unable to load campus places', error);
    }
  }

  Future<RouteModel> getRoute({
    required double startLat,
    required double startLng,
    required String destinationId,
  }) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        'route',
        queryParameters: {
          'start_lat': startLat,
          'start_lng': startLng,
          'destination_id': destinationId,
        },
      );

      return RouteModel.fromJson(response.data ?? const {});
    } on DioException catch (error) {
      throw ApiException('Unable to find route', error);
    }
  }

  Future<List<RouteModel>> getRouteOptions({
    required double startLat,
    required double startLng,
    required String destinationId,
  }) async {
    try {
      final response = await _dio.get<List<dynamic>>('route/options',
          queryParameters: {
            'start_lat': startLat,
            'start_lng': startLng,
            'destination_id': destinationId,
          });
      return (response.data ?? const [])
          .cast<Map<String, dynamic>>()
          .map(RouteModel.fromJson)
          .toList();
    } on DioException catch (error) {
      final data = error.response?.data;
      if (error.response?.statusCode == 404 && data is Map && data['detail'] == 'Not Found') {
        throw StateError('The updated campus map is not available on this server yet.');
      }
      throw ApiException('Unable to find route options', error);
    }
  }

  Future<RouteModel> reroute(
      {required double currentLat,
      required double currentLng,
      required String destinationId,
      String? routeKey}) async {
    try {
      final response =
          await _dio.get<Map<String, dynamic>>('reroute', queryParameters: {
        'current_lat': currentLat,
        'current_lng': currentLng,
        'destination_id': destinationId,
        if (routeKey != null) 'route_key': routeKey,
      });
      return RouteModel.fromJson(response.data ?? const {});
    } on DioException catch (error) {
      throw ApiException('Unable to recalculate route', error);
    }
  }
}

class ApiException implements Exception {
  ApiException(this.message, this.cause);
  final String message;
  final DioException cause;

  @override
  String toString() {
    switch (cause.type) {
      case DioExceptionType.connectionError:
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return 'Can’t reach the NavAR server. Check your connection and try again.';
      default:
        break;
    }

    final data = cause.response?.data;
    final detail = data is Map ? data['detail'] : null;
    return detail == null ? message : '$message: $detail';
  }
}
