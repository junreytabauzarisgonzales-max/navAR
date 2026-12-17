import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:msu_tcto_navar_flutter/widgets/ar_chevron_overlay.dart';
import 'package:msu_tcto_navar_flutter/widgets/camera_model_arrow.dart';
import 'package:msu_tcto_navar_flutter/widgets/native_ar_scene.dart';

void main() {
  testWidgets('AR sends fixed route geometry and uses text until anchors are visible',
      (tester) async {
    const codec = StandardMethodCodec();
    final messenger = tester.binding.defaultBinaryMessenger;
    String? channel;
    Map<Object?, Object?>? packet;
    var viewsCreated = 0;
    messenger.setMockMethodCallHandler(SystemChannels.platform_views,
        (call) async {
      if (call.method == 'create') {
        viewsCreated++;
        final args = call.arguments as Map;
        channel = 'msutcto/campus_ar/${args['id']}';
        final nativeChannel = MethodChannel(channel!);
        messenger.setMockMethodCallHandler(nativeChannel, (call) async {
          if (call.method == 'update') {
            packet = call.arguments as Map<Object?, Object?>;
          }
          return null;
        });
        return 1;
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
      if (channel != null) {
        messenger.setMockMethodCallHandler(MethodChannel(channel!), null);
      }
    });
    await tester.runAsync(() async {
      await rootBundle.loadString('assets/models/location_pin_3d.gltf');
    });

    const start = LatLng(5.039, 119.744);
    const next = LatLng(5.040, 119.744);
    final position = Position(
        latitude: start.latitude,
        longitude: start.longitude,
        timestamp: DateTime.now(),
        accuracy: 3,
        altitude: 0,
        altitudeAccuracy: 0,
        heading: 0,
        headingAccuracy: 0,
        speed: 0,
        speedAccuracy: 0);
    Future<void> render({bool arrived = false, String? warning,
        bool onMappedSegment = true, bool hasFix = true, bool hasRoute = true,
        double? heading = 270}) async {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: NativeArScene(
                  position: hasFix ? position : null,
                  segmentStart: start,
                  nextPoint: hasRoute ? next : null,
                  destination: next,
                  onFrame: (_) {},
                  recalibration: 0,
                  guidanceWarning: warning,
                  onMappedSegment: onMappedSegment,
                   deviceHeading: warning == null ? heading : null,
                  overlayPadding: EdgeInsets.zero,
                  arrived: arrived))));
      await tester.pump();
      await tester.pump();
    }

    Future<void> frame({required bool tracking, required bool visible, double? heading}) async {
      await messenger.handlePlatformMessage(
          channel!,
          codec.encodeMethodCall(MethodCall('frame', {
            'tracking': tracking,
             'arrowVisible': visible,
             'deviceHeading': heading,
          })),
          null);
      await tester.pump();
    }

    await render(hasFix: false, hasRoute: false);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    await tester.pump();
    expect(find.byType(AndroidView), findsOneWidget);
    expect(viewsCreated, 1);
    expect(packet!['accuracy'], 0);
    expect(packet!['lat'], isNull);
    expect(packet!['arrows'], isEmpty);
    expect(find.text('Waiting for GPS to locate you.'), findsOneWidget);
    await render(hasRoute: false, heading: null);
    await frame(tracking: false, visible: false, heading: 270);
    expect(find.text('Follow the mini-map to the nearest mapped walkway.'), findsOneWidget);
    expect(packet!['arrows'], isEmpty);
    await frame(tracking: false, visible: false);
    expect(find.byType(ArChevronOverlay), findsNothing);
    await render();
    expect(find.byType(CameraModelArrow), findsNothing);
    expect(find.byType(ArChevronOverlay), findsNothing);
    expect(find.text('Turn right toward the walkway.'), findsOneWidget);
    final trail = (packet!['arrows'] as List).cast<Map>();
    expect(trail, hasLength(4));
    expect(packet!['destination'], {'lat': next.latitude, 'lng': next.longitude});
    expect(trail.first['lat'], greaterThan(start.latitude));
    expect(trail.last['lat'], lessThan(next.latitude));
    await render(onMappedSegment: false);
    expect(packet!['arrows'], isEmpty);
    await render();
    expect(packet!['arrows'], hasLength(4));
    await frame(tracking: true, visible: false);
    expect(find.text('Turn right toward the walkway.'), findsOneWidget);
    await frame(tracking: true, visible: true);
    expect(find.text('Turn right toward the walkway.'), findsNothing);
    await frame(tracking: false, visible: false);
    expect(find.text('Turn right toward the walkway.'), findsOneWidget);
    await render(warning: 'Compass unavailable');
    expect(find.byType(ArChevronOverlay), findsNothing);
    expect(find.text('Compass unavailable'), findsOneWidget);
    await render(arrived: true);
    expect(find.byType(ArChevronOverlay), findsNothing);
    expect(packet!['arrows'], isEmpty);
    expect(viewsCreated, 1);
  }, variant: const TargetPlatformVariant({TargetPlatform.android}));
}
