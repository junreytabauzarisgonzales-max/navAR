import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:msu_tcto_navar_flutter/widgets/campus_route_minimap.dart';

class _OfflineTiles extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      const AssetImage('assets/msu_map.png');
}

void main() {
  testWidgets('minimap follows the filtered fix and replaces a rerouted line',
      (tester) async {
    const start = LatLng(5.039, 119.744);
    const user = LatLng(5.0392, 119.744);
    const corner = LatLng(5.0393, 119.7443);
    const destination = LatLng(5.0394, 119.744);
    Widget view(LatLng fix, List<LatLng> waypoints) => MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 140,
              height: 126,
              child: CampusRouteMinimap(
                user: fix,
                destination: destination,
                waypoints: waypoints,
                tileProvider: _OfflineTiles(),
              ),
            ),
          ),
        );

    await tester.pumpWidget(view(start, [start, destination]));
    await tester.pumpAndSettle();
    final reroute = [user, corner, destination];
    await tester.pumpWidget(view(user, reroute));
    await tester.pumpAndSettle();
    final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
    expect(map.mapController!.camera.center, user);
    expect(tester.widget<MarkerLayer>(find.byType(MarkerLayer)).markers.last.point, user);
    final line = tester.widget<PolylineLayer>(find.byType(PolylineLayer));
    expect(line.polylines.single.points, reroute);
    await tester.pumpWidget(const SizedBox());
  });
}
