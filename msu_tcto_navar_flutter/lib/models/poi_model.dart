import 'package:latlong2/latlong.dart';

class Poi {
  const Poi({
    required this.id,
    required this.name,
    required this.building,
    required this.category,
    required this.floor,
    required this.zone,
    required this.position,
    this.distanceMeters,
    this.bearingDegrees,
    this.description = '',
    this.indoorDirections = '',
    this.imageUrl,
    this.imageCaption,
    this.imageSource,
  });

  final String id;
  final String name;
  final String building;
  final String category;
  final String floor;
  final String zone;
  final LatLng position;
  final double? distanceMeters;
  final double? bearingDegrees;
  final String description;
  final String indoorDirections;
  final String? imageUrl;
  final String? imageCaption;
  final String? imageSource;

  factory Poi.fromJson(Map<String, dynamic> json) {
    final coordinates = json['coordinates'] as Map<String, dynamic>;

    return Poi(
      id: json['id'] as String,
      description: json['description'] as String? ?? '',
      indoorDirections: json['indoor_directions'] as String? ?? '',
      imageUrl: json['image_url'] as String?,
      imageCaption: json['image_caption'] as String?,
      imageSource: json['image_source'] as String?,
      name: json['name'] as String,
      building: json['building'] as String,
      category: json['category'] as String,
      floor: json['floor'] as String,
      zone: json['zone'] as String,
      position: LatLng(
        (coordinates['lat'] as num).toDouble(),
        (coordinates['lng'] as num).toDouble(),
      ),
      distanceMeters: (json['distance_meters'] as num?)?.toDouble(),
      bearingDegrees: (json['bearing_degrees'] as num?)?.toDouble(),
    );
  }
}

typedef PoiModel = Poi;
