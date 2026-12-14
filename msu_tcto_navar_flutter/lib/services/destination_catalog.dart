import '../models/poi_model.dart';

class DestinationEntry {
  const DestinationEntry(this.poi, {this.offices});
  final Poi poi;
  final List<Poi>? offices;
  bool get isBuilding => offices != null;
  String get title => isBuilding ? poi.building : poi.name;
  String get subtitle => isBuilding
      ? '${offices!.length} destination${offices!.length == 1 ? "" : "s"} in this building'
      : [poi.building, poi.floor].where((part) => part.trim().isNotEmpty).join(' - ');
}

/// Buildings are derived from real POI records; office IDs and coordinates stay intact.
List<DestinationEntry> destinationEntries(List<Poi> pois, String category) {
  final result = <DestinationEntry>[];
  if (category == 'All' || category == 'Buildings') {
    final groups = <String, List<Poi>>{};
    for (final poi in pois) {
      if (poi.building.trim().isNotEmpty) {
        groups.putIfAbsent(poi.building.trim(), () => []).add(poi);
      }
    }
    result.addAll(groups.values
        .map((offices) => DestinationEntry(offices.first, offices: offices)));
  }
  if (category != 'Buildings') {
    result.addAll(pois
        .where((p) =>
            category != 'All' || !p.category.toLowerCase().contains('building'))
        .map((p) => DestinationEntry(p)));
  }
  return result;
}
