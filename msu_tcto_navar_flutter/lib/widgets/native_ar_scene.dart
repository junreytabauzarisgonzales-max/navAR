import 'package:campus_ar/campus_ar.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import '../services/ar_chevron_model.dart';
import '../services/ar_guidance_math.dart';
import '../services/ar_model.dart';
import 'camera_guidance_view.dart';

bool get supportsNativeAr =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

class NativeArScene extends StatefulWidget {
  const NativeArScene(
      {super.key,
      required this.position,
      required this.nextPoint,
      required this.destination,
      required this.onFrame,
      required this.recalibration,
      required this.segmentStart,
      required this.guidanceWarning,
      this.deviceHeading,
      this.followingPoint,
      this.upcomingWaypoints = const [],
      this.routePosition,
      this.onMappedSegment = true,
      this.overlayPadding =
          const EdgeInsets.fromLTRB(24, 205, 24, 170),
      this.arrived = false});
  final Position? position;
  final LatLng? segmentStart;
  final LatLng? nextPoint;
  final LatLng? followingPoint;
  final LatLng? routePosition;
  final List<LatLng> upcomingWaypoints;
  final bool onMappedSegment;
  final LatLng destination;
  final ValueChanged<Map<String, dynamic>> onFrame;
  final int recalibration;
  final bool arrived;
  final double? deviceHeading;
  final String? guidanceWarning;
  final EdgeInsets overlayPadding;
  @override
  State<NativeArScene> createState() => NativeArSceneState();
}

class NativeArSceneState extends State<NativeArScene> {
  MethodChannel? _channel;
  Map<String, dynamic>? _models;
  String? _modelError;
  bool _routeChevronsVisible = false;
  double? _nativeHeading;
  DateTime? _nativeHeadingAt;
  @override
  void initState() {
    super.initState();
    _loadModel();
  }

  Future<void> _loadModel() async {
    try {
      final pin = await ArModel.load('assets/models/location_pin_3d.gltf');
      final redPin = [
        for (final (index, part) in pin.primitives.indexed)
          {...part, 'color': index == 0 ? [1.0, .16, .18, 1.0] : [.72, .06, .10, 1.0]},
      ];
      if (!mounted) return;
      setState(() => _models = {
            'arrowModel': arWalkwayModel.primitives,
            'pinModel': redPin,
          });
    } catch (_) {
      if (!mounted) return;
      setState(
          () => _modelError = 'Unable to load AR models. Use the mini-map.');
      widget.onFrame({'tracking': false, 'error': true, 'status': _modelError});
    }
  }

  LatLng? get _user {
    final position = widget.position;
    return position == null ? null : LatLng(position.latitude, position.longitude);
  }

  double get _bearing {
    final user = _user;
    final target = widget.nextPoint ?? widget.destination;
    return user == null ? 0 : const Distance().bearing(user, target) % 360;
  }

  List<GroundArrow> get _chevrons {
    final routePosition = widget.routePosition ?? _user;
    return routePosition == null || widget.arrived || !widget.onMappedSegment ||
            widget.guidanceWarning != null
        ? const []
        : nearbyRouteChevrons(routePosition, widget.segmentStart, widget.nextPoint,
            followingPoint: widget.followingPoint, ahead: widget.upcomingWaypoints);
  }

  Map<String, dynamic> get _packet {
    final user = _user;
    final position = widget.position;
    return {
      'arrived': widget.arrived,
      if (user != null) 'lat': user.latitude,
      if (user != null) 'lng': user.longitude,
      'accuracy': position?.accuracy ?? 0.0,
      if (widget.deviceHeading != null) 'deviceHeading': widget.deviceHeading,
      'timestamp': position?.timestamp.millisecondsSinceEpoch ?? 0,
      'bearing': _bearing,
      'arrows': [for (final chevron in _chevrons) chevron.toJson()],
      'showArrivalPin': user != null && widget.guidanceWarning == null &&
          (widget.arrived || (widget.onMappedSegment &&
              const Distance()(user, widget.destination) <= 20)),
      'destination': {
        'lat': widget.destination.latitude,
        'lng': widget.destination.longitude
      },
    };
  }

  void _created(int id) {
    _channel = MethodChannel('msutcto/campus_ar/$id');
    _channel!.setMethodCallHandler((call) async {
      if (mounted && call.method == 'frame' && call.arguments is Map) {
        final frame = Map<String, dynamic>.from(call.arguments as Map);
        final visible = frame['tracking'] == true && frame['arrowVisible'] == true;
        final reported = frame['deviceHeading'];
        final heading = reported is num && reported.isFinite ? reported.toDouble() : null;
        _nativeHeadingAt = heading == null ? null : DateTime.now();
        if (visible != _routeChevronsVisible ||
            (widget.deviceHeading == null && heading != _nativeHeading)) {
          setState(() {
            _routeChevronsVisible = visible;
            _nativeHeading = heading;
          });
        } else {
          _nativeHeading = heading;
        }
        widget.onFrame(frame);
      }
    });
    _update();
  }

  Future<void> _update() async {
    try {
      await _channel?.invokeMethod<void>('update', _packet);
    } on PlatformException catch (e) {
      if (mounted) {
        widget.onFrame({
          'tracking': false,
          'error': true,
          'status': 'AR unavailable: ${e.message}'
        });
      }
    }
  }

  Future<void> suspend() async {
    try {
      await _channel?.invokeMethod<void>('suspend');
    } on PlatformException {/* Removal still disposes the native view. */}
  }

  @override
  void didUpdateWidget(NativeArScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.nextPoint != widget.nextPoint ||
        oldWidget.segmentStart != widget.segmentStart ||
        oldWidget.onMappedSegment != widget.onMappedSegment ||
        oldWidget.destination != widget.destination ||
        oldWidget.recalibration != widget.recalibration) {
      _routeChevronsVisible = false;
    }
    // Native frame callbacks redraw labels, not the geographic input packet.
    if (oldWidget.position != widget.position ||
        oldWidget.nextPoint != widget.nextPoint ||
        oldWidget.destination != widget.destination ||
        oldWidget.deviceHeading != widget.deviceHeading ||
        oldWidget.guidanceWarning != widget.guidanceWarning ||
        oldWidget.routePosition != widget.routePosition ||
        oldWidget.segmentStart != widget.segmentStart ||
        oldWidget.followingPoint != widget.followingPoint ||
        !listEquals(oldWidget.upcomingWaypoints, widget.upcomingWaypoints) ||
        oldWidget.onMappedSegment != widget.onMappedSegment ||
        oldWidget.arrived != widget.arrived) {
      _update();
    }
    if (oldWidget.recalibration != widget.recalibration) {
      _channel?.invokeMethod<void>('recalibrate');
    }
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_modelError != null) {
      return Center(
          child:
              Text(_modelError!, style: const TextStyle(color: Colors.white)));
    }
    final models = _models;
    final nativeHeadingFresh = _nativeHeadingAt != null &&
        DateTime.now().difference(_nativeHeadingAt!) <= const Duration(seconds: 2);
    final heading = widget.deviceHeading ?? (nativeHeadingFresh ? _nativeHeading : null);
    final user = _user;
    final first = _chevrons.firstOrNull;
    final direction = heading == null || first == null || user == null
        ? null
        : cameraDirection(relativeYaw(
            const Distance().bearing(user, first.position), heading));
    // Never draw a screen-fixed 3D model in AR. If the world-anchored route
    // is outside the camera view, tell the user which way to look instead.
    final hint = widget.guidanceWarning ??
        (user == null
            ? 'Waiting for GPS to locate you.'
            : first == null
                ? 'Follow the mini-map to the nearest mapped walkway.'
                : switch (direction) {
                    CameraDirection.left => 'Turn left toward the walkway.',
                    CameraDirection.right => 'Turn right toward the walkway.',
                    CameraDirection.behind => 'Turn around to see the walkway.',
                    _ => 'Move slowly and look along the walkway.',
                  });
    return Stack(fit: StackFit.expand, children: [
      if (models != null)
        if (defaultTargetPlatform == TargetPlatform.android)
          AndroidView(
              viewType: campusArViewType,
              creationParams: {..._packet, ...models},
              creationParamsCodec: const StandardMessageCodec(),
              onPlatformViewCreated: _created)
        else
          UiKitView(
              viewType: campusArViewType,
              creationParams: {..._packet, ...models},
              creationParamsCodec: const StandardMessageCodec(),
              onPlatformViewCreated: _created)
      else
        const SizedBox.expand(),
      if (!_routeChevronsVisible && !widget.arrived)
        Positioned.fill(
            top: widget.overlayPadding.top,
            bottom: widget.overlayPadding.bottom,
            left: widget.overlayPadding.left,
            right: widget.overlayPadding.right,
            child: IgnorePointer(
                child: CameraGuidanceOverlay(
                     yaw: 0,
                     warning: hint,
                    arrived: false))),
    ]);
  }
}
