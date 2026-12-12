import 'dart:async';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import '../constants/app_colors.dart';
import '../models/poi_model.dart';
import '../models/route_model.dart';
import '../services/navigation_progress.dart';
import '../services/api_service.dart';
import '../widgets/route_following_map.dart';
import '../widgets/navigation_view_panel.dart';
import '../widgets/poi_image.dart';
import '../widgets/floating_destination_card.dart';
import '../widgets/native_ar_scene.dart';
import '../services/navigation_mode.dart';
import '../widgets/camera_direction_arrow.dart';
import '../widgets/campus_route_minimap.dart';
import '../services/ar_guidance_math.dart';
import '../services/navigation_sensor_fusion.dart';

class NavigationScreen extends StatefulWidget {
  const NavigationScreen(
      {super.key,
      required this.poi,
      required this.route,
      required this.initialPosition});
  final Poi poi;
  final RouteModel route;
  final Position initialPosition;
  @override
  State<NavigationScreen> createState() => _NavigationScreenState();
}

class _NavigationScreenState extends State<NavigationScreen>
    with WidgetsBindingObserver {
  CameraController? _camera;
  final _sensors = NavigationSensorFusion();
  Future<void>? _cameraOpening;
  StreamSubscription<Position>? _location;
  late NavigationProgress _progress;
  late RouteModel _route;
  bool _rerouting = false;
  bool _detailsExpanded = false;
  bool _showMinimap = true;
  late Position _position;
  late final ValueNotifier<Position> _destinationPosition;
  GuidanceMode _mode = GuidanceMode.map;
  bool get _cameraView => _mode != GuidanceMode.map;
  bool get _arView => _mode == GuidanceMode.ar;
  bool _arrivalShown = false, _destinationSheetOpen = false;
  ArAvailability _arAvailability = ArAvailability.unknown;
  bool _switchingMode = false;
  int _modeRequest = 0, _recalibration = 0;
  String _arStatus = 'Scan the ground to place walkway arrows';
  String? _modeNotice;
  bool _arTracking = false;
  CameraDirection? _arDirection;
  DateTime? _poorGuidanceSince;
  String? _gpsError;
  int _cameraRequest = 0;
  StreamSubscription<CompassEvent>? _compass;
  Timer? _sensorTimer;
  double? _deviceHeading;
  DateTime? _headingTime;
  bool _foreground = true;
  CameraDirection? _direction;
  LatLng get _arrivalPoint => _route.arrivalPoint ?? widget.poi.position;

  double get _relativeAngle =>
      relativeYaw(_progress.bearing, _deviceHeading ?? 0);

  void _updateDirection() {
    _direction = _guidanceWarning == null
        ? cameraDirection(_relativeAngle, previous: _direction)
        : null;
  }

  String? get _guidanceWarning {
    final now = DateTime.now();
    if (_gpsError != null ||
        now.difference(_position.timestamp).inSeconds > 15 ||
        !_position.accuracy.isFinite ||
        _position.accuracy <= 0 ||
        _position.accuracy > 15) {
      return 'GPS accuracy is low. Use Map view and wait for a clearer signal.';
    }
    if (_deviceHeading == null ||
        _headingTime == null ||
        now.difference(_headingTime!).inSeconds > 5) {
      return 'Compass unavailable or inaccurate. Move away from metal, move your phone in a figure eight, or use Map view.';
    }
    if (_progress.nextPoint == null) return 'No route waypoint. Use Map view.';
    return null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _route = widget.route;
    _progress = NavigationProgress(_route);
    _position =
        _sensors.updatePosition(widget.initialPosition) ?? widget.initialPosition;
    FlutterCompass.updateLocation(_position.latitude, _position.longitude,
        altitude: _position.altitude);
    _destinationPosition = ValueNotifier(_position);
    _refreshArAvailability();
    _compass = FlutterCompass.events?.listen((event) {
      if (!mounted || !_foreground) return;
      final now = DateTime.now();
      setState(() {
        _deviceHeading = _sensors.updateHeading(event, now);
        _headingTime = _deviceHeading == null ? null : now;
        _updateDirection();
      });
    }, onError: (Object error) {
      if (mounted) setState(() => _deviceHeading = null);
    });
    _sensorTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !_foreground || !_cameraView || _switchingMode) return;
      setState(() {});
      if (_mode == GuidanceMode.camera && _camera != null) {
        if (_guidanceWarning == null) {
          _poorGuidanceSince = null;
        } else {
          _poorGuidanceSince ??= DateTime.now();
          if (DateTime.now().difference(_poorGuidanceSince!).inSeconds >= 15) {
            _selectMode(GuidanceMode.map,
                notice:
                    'Camera guidance needs reliable GPS and compass readings. Continuing with the map.');
          }
        }
      }
    });
    _progress.update(
        LatLng(_position.latitude, _position.longitude), _position.accuracy);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkArrival());
    _location = Geolocator.getPositionStream(
            locationSettings: const LocationSettings(
                accuracy: LocationAccuracy.high, distanceFilter: 0))
        .listen((sample) {
      if (!mounted || !_foreground) return;
      final position = _sensors.updatePosition(sample);
      if (position == null) return;
      FlutterCompass.updateLocation(position.latitude, position.longitude,
          altitude: position.altitude);
      setState(() {
        _position = position;
        _gpsError = null;
        _progress.update(
            LatLng(position.latitude, position.longitude), position.accuracy);
        _updateDirection();
      });
      _destinationPosition.value = position;
      _checkArrival();
    }, onError: (Object error) {
      if (mounted) setState(() => _gpsError = 'Location updates unavailable.');
    });
  }

  @override
  void dispose() {
    ++_cameraRequest;
    ++_modeRequest;
    WidgetsBinding.instance.removeObserver(this);
    _location?.cancel();
    _destinationPosition.dispose();
    _compass?.cancel();
    _sensorTimer?.cancel();
    _camera?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _foreground = false;
      _sensors.reset();
      _deviceHeading = null;
      _headingTime = null;
      _poorGuidanceSince = null;
      ++_cameraRequest;
      final camera = _camera;
      _camera = null;
      camera?.dispose();
    }
    if (state == AppLifecycleState.resumed) {
      _foreground = true;
      if (_mode == GuidanceMode.camera) _openCamera();
      _checkArrival();
    }
  }

  Future<void> _openCamera() {
    final opening = _initializeCamera();
    _cameraOpening = opening;
    return opening;
  }

  Future<void> _initializeCamera() async {
    final request = ++_cameraRequest;
    CameraController? pending;
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) throw Exception('No camera available');
      final description = cameras.firstWhere(
          (c) => c.lensDirection == CameraLensDirection.back,
          orElse: () => cameras.first);
      final controller = CameraController(description, ResolutionPreset.medium,
          enableAudio: false);
      pending = controller;
      await controller.initialize();
      if (!mounted || request != _cameraRequest) {
        await controller.dispose();
        return;
      }
      await _camera?.dispose();
      if (!mounted || request != _cameraRequest) {
        await controller.dispose();
        return;
      }
      setState(() {
        _camera = controller;
      });
    } catch (error) {
      await pending?.dispose();
      if (mounted && request == _cameraRequest) {
        _selectMode(GuidanceMode.map,
            notice: 'Camera unavailable. Continue using the map.');
      }
    }
  }

  Future<ArAvailability> _refreshArAvailability() async {
    final status = await NavigationCapabilities.checkAr();
    if (mounted) {
      setState(() {
        _arAvailability = status;
      });
    }
    return status;
  }

  Future<void> _startGuidance() async {
    if (_switchingMode) return;
    final request = _modeRequest;
    final status = await _refreshArAvailability();
    if (!mounted || request != _modeRequest) return;
    await _selectMode(NavigationCapabilities.preferred(status));
  }

  Future<void> _selectMode(GuidanceMode selected, {String? notice}) async {
    final request = ++_modeRequest;
    ++_cameraRequest;
    final camera = _camera;
    final opening = _cameraOpening;
    setState(() {
      _mode = GuidanceMode.map;
      _camera = null;
      _modeNotice = notice;
      _switchingMode = true;
      _arTracking = false;
      _arDirection = null;
      _poorGuidanceSince = null;
    });
    await camera?.dispose();
    await opening;
    // Unmount the previous platform view before another camera takes ownership.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || request != _modeRequest) return;
    if (selected == GuidanceMode.ar) {
      final status = await _refreshArAvailability();
      if (!mounted || request != _modeRequest) return;
      if (status != ArAvailability.installed &&
          status != ArAvailability.needsInstall) {
        selected = GuidanceMode.camera;
        notice = 'AR is unavailable on this device. Using camera guidance.';
      } else {
        final permission = await Permission.camera.request();
        if (!mounted || request != _modeRequest) return;
        if (!permission.isGranted) {
          selected = GuidanceMode.map;
          notice =
              'Camera permission is needed for AR. Continue using the map.';
        }
      }
    }
    setState(() {
      _mode = selected;
      _modeNotice = notice;
      _switchingMode = false;
      _arStatus = 'Scan the ground to place walkway arrows';
    });
    if (selected == GuidanceMode.camera) await _openCamera();
  }

  void _onArFrame(Map<String, dynamic> frame) {
    if (!mounted || !_arView) return;
    if (frame['error'] == true) {
      _selectMode(GuidanceMode.camera,
          notice:
              '${frame['status'] ?? 'AR unavailable'}. Using camera guidance.');
      return;
    }
    setState(() {
      _arStatus = frame['status'] as String? ?? _arStatus;
      _arTracking = frame['tracking'] == true;
      final heading = (frame['deviceHeading'] as num?)?.toDouble();
      _arDirection = heading != null && heading.isFinite && _arTracking
          ? cameraDirection(relativeYaw(_progress.bearing, heading),
              previous: _arDirection)
          : null;
    });
  }

  Future<void> _recalculateRoute() async {
    if (_rerouting) return;
    final position = _position;
    if (_gpsError != null ||
        !position.accuracy.isFinite ||
        position.accuracy <= 0 ||
        position.accuracy > 15 ||
        DateTime.now().difference(position.timestamp).inSeconds > 15) {
      setState(() =>
          _modeNotice = 'Wait for an accurate GPS fix before recalculating.');
      return;
    }
    setState(() => _rerouting = true);
    try {
      final route = await ApiService().getRoute(
          startLat: position.latitude,
          startLng: position.longitude,
          destinationId: widget.poi.id);
      if (!mounted) return;
      if (route.waypoints.isEmpty) {
        throw StateError('No route returned');
      }
      setState(() {
        _route = route;
        _progress = NavigationProgress(route)
          ..update(LatLng(_position.latitude, _position.longitude),
              _position.accuracy);
        _arrivalShown = false;
        _modeNotice = 'Route updated from your GPS position.';
        _updateDirection();
      });
    } catch (_) {
      if (mounted) {
        setState(() => _modeNotice =
            'Unable to recalculate. Your existing route is still available.');
      }
    } finally {
      if (mounted) setState(() => _rerouting = false);
    }
  }

  bool _uncertainDestination(Position position) =>
      _gpsError != null ||
      !position.accuracy.isFinite ||
      position.accuracy <= 0 ||
      position.accuracy > 15 ||
      DateTime.now().difference(position.timestamp).inSeconds > 15;

  double _destinationDistance(Position position) =>
      const Distance(roundResult: false)(
          LatLng(position.latitude, position.longitude), _arrivalPoint);

  void _checkArrival() {
    if (!mounted ||
        !_foreground ||
        !_progress.arrived ||
        _arrivalShown ||
        _destinationSheetOpen ||
        _uncertainDestination(_position)) {
      return;
    }
    _arrivalShown = true;
    _arrival();
  }

  Future<void> _showDestinationDetails() async {
    if (_destinationSheetOpen) return;
    _destinationSheetOpen = true;
    await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (_) => SafeArea(
            child: SingleChildScrollView(
                child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                    child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(widget.poi.name,
                              style: const TextStyle(
                                  fontSize: 22, fontWeight: FontWeight.w800)),
                          const SizedBox(height: 12),
                          ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: SizedBox(
                                  height: 160,
                                  width: double.infinity,
                                  child: PoiImage(poi: widget.poi))),
                          const SizedBox(height: 16),
                          Text('${widget.poi.building} - ${widget.poi.floor}',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700)),
                          Text(widget.poi.zone),
                          const SizedBox(height: 12),
                          ValueListenableBuilder<Position>(
                              valueListenable: _destinationPosition,
                              builder: (_, position, __) => Text(
                                  '~${_destinationDistance(position).round()} m away (straight-line distance)'
                                  '${_uncertainDestination(position) ? " - GPS uncertain" : ""}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700))),
                          const SizedBox(height: 12),
                          Text(widget.poi.description),
                          const SizedBox(height: 12),
                          const Text(
                              'The map and chevrons follow the walking route. GPS does not confirm the office room or floor.',
                              style: TextStyle(
                                  color: AppColors.muted, fontSize: 12)),
                        ])))));
    _destinationSheetOpen = false;
    if (mounted) _checkArrival();
  }

  void _arrival() {
    showModalBottomSheet<void>(
        context: context,
        isDismissible: false,
        enableDrag: false,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (sheet) => SafeArea(
            child: SingleChildScrollView(
                child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const CircleAvatar(
                          radius: 28,
                          backgroundColor: Color(0xFF155724),
                          child:
                              Icon(Icons.check, color: Colors.white, size: 32)),
                      const SizedBox(height: 18),
                      const Text('You have arrived',
                          style: TextStyle(
                              fontSize: 28, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 6),
                      Text(
                          'You have reached the destination area for ${widget.poi.name}.',
                          style: const TextStyle(color: AppColors.muted)),
                      const SizedBox(height: 20),
                      ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: SizedBox(
                              height: 170,
                              width: double.infinity,
                              child: PoiImage(poi: widget.poi))),
                      const SizedBox(height: 16),
                      Text(widget.poi.name,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 21, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      Text('${widget.poi.building} · ${widget.poi.floor}',
                          textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      Text(widget.poi.description,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              color: AppColors.muted, height: 1.5)),
                      const SizedBox(height: 20),
                      SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                              onPressed: () {
                                Navigator.pop(sheet);
                                Navigator.pop(context);
                              },
                              child: const Text('Done · New destination'))),
                      TextButton(
                          onPressed: () {
                            Navigator.pop(sheet);
                            // Keep arrival acknowledged so GPS updates do not reopen it.
                          },
                          child: const Text('Continue navigation')),
                    ])))));
  }

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    final arrived = _progress.arrived && !_uncertainDestination(_position);
    final user = LatLng(_position.latitude, _position.longitude);
    final warning = _guidanceWarning;
    final media = MediaQuery.of(context);
    final detailsHeight = (media.size.height * .28).clamp(60.0, 210.0);
    final topInset = media.padding.top + 74;
    final bottomInset = media.padding.bottom + 100;
    final arrowTop = (topInset + (_detailsExpanded ? detailsHeight : 0) + 132)
        .clamp(0.0,
            (media.size.height - bottomInset - 1).clamp(0.0, double.infinity));
    final direction = _arView && _arTracking && _arDirection != null
        ? _arDirection!.label
        : warning == null
            ? _direction?.label ?? 'Waiting'
            : 'Use map';
    final instruction = arrived
        ? 'You have arrived at ${widget.poi.name}'
        : _cameraView && warning == null
            ? '$direction - toward the next waypoint'
            : _progress.instruction;
    return Scaffold(
        backgroundColor: const Color(0xFF0D1418),
        body: Stack(children: [
          if (!_cameraView)
            Positioned.fill(
                child: RouteFollowingMap(
                    route: _route,
                    position: _position,
                     destination: _arrivalPoint,
                    nextWaypoint: _progress.nextWaypoint,
                    locationError: _gpsError != null,
                    recalculating: _rerouting,
                    onRecalculate: _recalculateRoute,
                    overlayPadding: EdgeInsets.only(
                        top: topInset + (_detailsExpanded ? detailsHeight : 0),
                        bottom: bottomInset + (_modeNotice != null ? 76 : 0),
                        left: 8,
                        right: 8)))
          else if (_arView)
            Positioned.fill(
                child: NativeArScene(
                     position: _position,
                     nextPoint: _gpsError == null ? _progress.nextPoint : null,
                     segmentStart: _progress.segmentStart,
                     destination: _arrivalPoint,
                     arrived: arrived,
                     recalibration: _recalibration,
                     guidanceWarning: warning,
                     overlayPadding: EdgeInsets.fromLTRB(20, arrowTop, 20, bottomInset),
                     deviceHeading: warning == null ? _deviceHeading : null,
                    onFrame: _onArFrame))
          else if (camera != null && camera.value.isInitialized)
            Positioned.fill(child: Center(child: CameraPreview(camera))),
          if (_cameraView) ...[
            const Positioned.fill(
                child: IgnorePointer(
                    child: DecoratedBox(
                        decoration: BoxDecoration(
                            gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                  Colors.black54,
                  Colors.transparent,
                  Colors.black54
                ]))))),
            Positioned(
                top: arrowTop,
                bottom: bottomInset,
                left: 20,
                right: 20,
                 child: _arView
                     ? const SizedBox()
                     : camera == null
                        ? const Center(
                            child: CircularProgressIndicator(
                                color: AppColors.cyan))
                         : _foreground &&
                                 !arrived &&
                                 warning == null &&
                                 _direction != null
                             ? Center(
                                  child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: CameraDirectionArrow(
                                          yaw: _relativeAngle,
                                          direction: _direction!)))
                            : const SizedBox()),
          ],
          Positioned(
              top: media.padding.top + 8,
              left: 12,
              right: 12,
              child: NavigationViewPanel(
                  title: widget.poi.name,
                  mode: _mode,
                  arAvailability: _arAvailability,
                  expanded: _detailsExpanded,
                  switching: _switchingMode,
                  maxDetailsHeight: detailsHeight,
                  onToggleDetails: () =>
                      setState(() => _detailsExpanded = !_detailsExpanded),
                  onSelectMode: (mode) {
                    if (mode != _mode) _selectMode(mode);
                  },
                  onEndRoute: () => Navigator.pop(context),
                  details: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.poi.floor,
                            style: const TextStyle(color: Colors.white70)),
                        const SizedBox(height: 12),
                        Row(children: [
                          Expanded(
                              child: _metric(
                                  '${_progress.remainingMeters.round()} m',
                                  'REMAINING')),
                          Expanded(
                              child: _metric(
                                  _cameraView
                                      ? direction
                                      : '${(_progress.bearing + 360).round() % 360} deg',
                                  _cameraView ? 'DIRECTION' : 'NEXT WAYPOINT')),
                          Expanded(
                              child: _metric(
                                  '${(_progress.remainingMeters / 80).toStringAsFixed(1)} min',
                                  'WALK TIME')),
                        ]),
                        if (_gpsError != null)
                          Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(_gpsError!,
                                  style: const TextStyle(color: Colors.amber))),
                        if (_cameraView)
                          Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                  _arView
                                      ? _arStatus
                                       : warning ??
                                          'Follow the arrow to the next waypoint',
                                  style:
                                      const TextStyle(color: AppColors.cyan))),
                        if (_arView)
                          TextButton.icon(
                              onPressed: () => setState(() => _recalibration++),
                              icon: const Icon(Icons.center_focus_strong),
                              label: const Text('Recalibrate AR')),
                        if (!_cameraView)
                          TextButton.icon(
                              onPressed: _switchingMode ? null : _startGuidance,
                              icon: const Icon(Icons.explore_outlined),
                              label:
                                  const Text('Start best available guidance')),
                      ]))),
          if (_cameraView)
            Positioned(
                top: topInset + (_detailsExpanded ? detailsHeight : 0),
                left: 16,
                right: 16,
                child: FloatingDestinationCard(
                    poi: widget.poi,
                    distanceMeters: _destinationDistance(_position),
                    uncertain: _uncertainDestination(_position),
                    arrived: arrived,
                    onTap: _showDestinationDetails)),
           if (_cameraView && !_arView && warning != null)
            Positioned(
                bottom: bottomInset + 8,
                left: 16,
                right: 16,
                child: IgnorePointer(
                     child: _overlayMessage(warning, Colors.amber))),
           if (_cameraView)
             Positioned(
                 right: 12,
                 bottom: bottomInset +
                     (_modeNotice != null || (!_arView && warning != null)
                         ? 88
                         : 4),
                 child: Column(
                   crossAxisAlignment: CrossAxisAlignment.end,
                   children: [
                     if (_showMinimap)
                       SizedBox(
                         width: 140,
                         height: 126,
                         child: ClipRRect(
                           borderRadius: BorderRadius.circular(12),
                           child: CampusRouteMinimap(
                             user: user,
                              destination: _arrivalPoint,
                             waypoints: _route.waypoints,
                           ),
                         ),
                       ),
                     IconButton.filledTonal(
                       tooltip: _showMinimap ? 'Hide mini-map' : 'Show mini-map',
                       onPressed: () =>
                           setState(() => _showMinimap = !_showMinimap),
                       icon: Icon(_showMinimap ? Icons.map : Icons.map_outlined),
                     ),
                   ],
                 )),
          Positioned(
              left: 12,
              right: 12,
              bottom: media.padding.bottom + 8,
              child: _overlayMessage(
                  '${_progress.remainingMeters.round()} m remaining - $instruction',
                  Colors.white)),
          if (_modeNotice != null)
            Positioned(
                left: 12,
                right: 12,
                bottom: bottomInset + 8,
                child: Material(
                    color: const Color(0xEE121820),
                    borderRadius: BorderRadius.circular(12),
                    child: Row(children: [
                      Expanded(
                          child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Text(_modeNotice!,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      color: Colors.amber, fontSize: 12)))),
                      IconButton(
                          tooltip: 'Dismiss notice',
                          onPressed: () => setState(() => _modeNotice = null),
                          icon: const Icon(Icons.close,
                              color: Colors.white70, size: 18)),
                    ]))),
        ]));
  }

  Widget _overlayMessage(String text, Color color) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
          color: const Color(0xEE121820),
          borderRadius: BorderRadius.circular(14)),
      child: Text(text,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
              color: color, fontSize: 13, fontWeight: FontWeight.w600)));

  Widget _metric(String value, String label) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value,
                style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 20))),
        const SizedBox(height: 4),
        Text(label,
            style: const TextStyle(
                color: Colors.white54, fontSize: 9, letterSpacing: .7))
      ]);
}
