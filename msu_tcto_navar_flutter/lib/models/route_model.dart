import 'package:latlong2/latlong.dart';

class RouteModel {
  const RouteModel({
    required this.destinationId,
    required this.totalDistanceMeters,
    required this.estimatedWalkTimeMinutes,
    required this.waypoints,
    required this.turnInstructions,
    this.routeKey,
    this.routeLabel,
    this.hasApproach = false,
    this.arrivalRadiusMeters = 5,
  });

  final String destinationId;
  final double totalDistanceMeters;
  final double estimatedWalkTimeMinutes;
  final List<LatLng> waypoints;
  final List<String> turnInstructions;
  final String? routeKey, routeLabel;
  final bool hasApproach;
  final double arrivalRadiusMeters;

  LatLng? get arrivalPoint => waypoints.isEmpty ? null : waypoints.last;

  factory RouteModel.fromJson(Map<String, dynamic> json) {
    final rawWaypoints = json['waypoints'] as List<dynamic>? ?? const [];
    final snapPoint = (json['start_snap'] as Map?)?['point'] as Map?;
    final rawStart = rawWaypoints.firstOrNull as Map?;
    final rawInstructions = (json['turn_instructions'] ??
            json['turn_by_turn_instructions']) as List<dynamic>? ??
        const [];

    return RouteModel(
      routeKey: json['route_key'] as String?,
      routeLabel: json['route_label'] as String?,
      hasApproach: snapPoint != null && rawStart != null &&
          (snapPoint['lat'] != rawStart['lat'] || snapPoint['lng'] != rawStart['lng']),
      destinationId: json['destination_id'] as String,
      totalDistanceMeters: (json['total_distance_meters'] as num).toDouble(),
      estimatedWalkTimeMinutes:
          (json['estimated_walk_time_minutes'] as num).toDouble(),
      waypoints: rawWaypoints.map((item) {
        final point = item as Map<String, dynamic>;
        return LatLng(
          (point['lat'] as num).toDouble(),
          (point['lng'] as num).toDouble(),
        );
      }).toList(growable: false),
      turnInstructions:
          rawInstructions.map((item) => item as String).toList(growable: false),
    );
  }
}

typedef RouteResponse = RouteModel;
