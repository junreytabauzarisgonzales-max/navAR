import 'dart:async';
import 'dart:ui' show ImageFilter;
import '../services/ar_guidance_math.dart';
import '../services/navigation_sensor_fusion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:permission_handler/permission_handler.dart';
import '../services/navigation_mode.dart';
import '../models/poi_model.dart';
import '../models/route_model.dart';
import '../services/api_service.dart';
import '../services/navigation_progress.dart';
import '../services/route_location_matcher.dart';
import '../widgets/native_ar_scene.dart';
import '../widgets/camera_guidance_view.dart';
import '../widgets/campus_route_minimap.dart';
import '../widgets/navigation_mode_picker.dart';

class ArNavScreen extends StatefulWidget {
  const ArNavScreen(
      {super.key,
      required this.poi,
      required this.route,
      required this.initialPosition});
  final Poi poi;
  final RouteModel route;
  final Position initialPosition;
  @override
  State<ArNavScreen> createState() => _ArNavScreenState();
}

class _ArNavScreenState extends State<ArNavScreen> with WidgetsBindingObserver {
  final _api = ApiService();
  final _sensors = NavigationSensorFusion();
  final _cameraKey = GlobalKey<CameraGuidanceViewState>();
  final _nativeKey = GlobalKey<NativeArSceneState>();
  bool _switchingView = false;
  late Position _position;
  late RouteModel _route;
  late NavigationProgress _progress;
  late RouteLocationMatcher _matcher;
  StreamSubscription<Position>? _gps;
  StreamSubscription<CompassEvent>? _compass;
  double? _heading;
  final _cameraYaw = ValueNotifier<double>(0);
  bool _rerouting = false, _foreground = true;
  bool _arReady = false;
  GuidanceMode _mode = GuidanceMode.map;
  DateTime? _headingAt;
  Timer? _sensorFreshness;
  bool _locationError = false;
  DateTime? _lastReroute;
  int _revision = 0;
  String _status = 'Scan the ground to place walkway arrows';
  LatLng get _user => LatLng(_position.latitude, _position.longitude);
  LatLng get _arrivalPoint => _route.arrivalPoint ?? widget.poi.position;
  bool get _arrived =>
      _progress.arrived &&
      _position.accuracy > 0 &&
      _position.accuracy <= 10 &&
      DateTime.now().difference(_position.timestamp).inSeconds <= 15;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _position =
        _sensors.updatePosition(widget.initialPosition) ?? widget.initialPosition;
    _setRoute(widget.route);
    FlutterCompass.updateLocation(_position.latitude, _position.longitude,
        altitude: _position.altitude);
    _prepareAr();
    _sensorFreshness = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _foreground) setState(() {});
    });
    _compass = FlutterCompass.events?.listen((event) {
      if (!mounted || !_foreground) return;
      final now = DateTime.now();
      final heading = _sensors.updateHeading(event, now);
      final availabilityChanged = (_heading == null) != (heading == null);
      _heading = heading;
      _headingAt = heading == null ? null : now;
      if (heading != null) {
        _cameraYaw.value = relativeYaw(_progress.bearing, heading);
      }
      // Camera subtree updates on every sensor event; the HUD/map need not rebuild.
      if (availabilityChanged || _mode == GuidanceMode.ar) setState(() {});
    }, onError: (Object e) {
      if (mounted) {
        setState(() {
          _heading = null;
          _headingAt = null;
        });
      }
    });
    _gps = Geolocator.getPositionStream(
            locationSettings: const LocationSettings(
                accuracy: LocationAccuracy.high, distanceFilter: 0))
        .listen(_onPosition, onError: (Object e) {
      if (mounted) {
        setState(() {
          _locationError = true;
          _status = 'GPS unavailable. Check location settings.';
        });
      }
    });
  }

  String? get _cameraWarning {
    if (_locationError ||
        !_position.accuracy.isFinite ||
        _position.accuracy <= 0 ||
        _position.accuracy > 15 ||
        DateTime.now().difference(_position.timestamp).inSeconds > 15) {
      return 'Waiting for reliable GPS. Follow Map view until the signal improves.';
    }
    if (_progress.nextPoint == null) return 'No route waypoint. Use Map view.';
    if (_heading == null ||
        _headingAt == null ||
        DateTime.now().difference(_headingAt!).inSeconds > 5) {
      return 'Hold the phone upright and calibrate the compass with a figure-eight motion, or use Map view.';
    }
    return null;
  }

  Future<void> _prepareAr() async {
    final availability = await NavigationCapabilities.checkAr();
    if (!mounted) return;
    _arReady = availability == ArAvailability.installed;
    _selectMode(NavigationCapabilities.preferred(availability),
        notice: _arReady
            ? 'Scan the ground to place walkway arrows'
            : 'Using Camera view. Native AR is unavailable on this phone.');
  }

  Future<void> _selectMode(GuidanceMode mode, {String? notice}) async {
    if (!mounted || _switchingView || (mode == GuidanceMode.ar && !_arReady)) {
      return;
    }
    setState(() => _switchingView = true);
    try {
      if (mode == GuidanceMode.ar) {
        final permission = await Permission.camera.request();
        if (!mounted) return;
        if (!permission.isGranted) {
          mode = GuidanceMode.map;
          notice = 'Allow camera access in Settings to use AR or Camera view.';
        }
      }
      if (_mode == GuidanceMode.camera && mode != GuidanceMode.camera) {
        await _cameraKey.currentState?.close();
      }
      if (_mode == GuidanceMode.ar && mode != GuidanceMode.ar) {
        await _nativeKey.currentState?.suspend();
      }
      if (!mounted) return;
      setState(() {
        _mode = mode;
        _status = notice ??
            (mode == GuidanceMode.ar
                ? 'Scan the ground to place walkway arrows'
                : mode == GuidanceMode.camera
                    ? 'Camera guidance uses GPS and compass.'
                    : 'Follow the campus walkway route.');
      });
    } finally {
      if (mounted) setState(() => _switchingView = false);
    }
  }

  void _setRoute(RouteModel route) {
    _route = route;
    _progress = NavigationProgress(route)..update(_user, _position.accuracy);
    _refreshActiveRoute();
    if (_heading != null) {
      _cameraYaw.value = relativeYaw(_progress.bearing, _heading!);
    }
  }

  void _refreshActiveRoute() {
    _matcher = RouteLocationMatcher(_route.waypoints
        .skip((_progress.nextWaypoint - 1).clamp(0, _route.waypoints.length))
        .toList());
  }

  void _onPosition(Position sample) {
    if (!mounted || !_foreground) return;
    final position = _sensors.updatePosition(sample);
    if (position == null) return;
    final previousWaypoint = _progress.nextWaypoint;
    setState(() {
      _position = position;
      FlutterCompass.updateLocation(position.latitude, position.longitude,
          altitude: position.altitude);
      _locationError = false;
      _progress.update(_user, position.accuracy);
    });
    if (_heading != null) {
      _cameraYaw.value = relativeYaw(_progress.bearing, _heading!);
    }
    if (previousWaypoint != _progress.nextWaypoint) _refreshActiveRoute();
    final match = _matcher.match(_user, position.accuracy, position.timestamp,
        now: DateTime.now(), expectedSegment: 0);
    if (!_arrived && match.reliable && match.distanceToRoute > 8) _reroute();
  }

  Future<void> _reroute() async {
    if (_rerouting ||
        (_lastReroute != null &&
            DateTime.now().difference(_lastReroute!).inSeconds < 10)) {
      return;
    }
    _lastReroute = DateTime.now();
    setState(() => _rerouting = true);
    try {
      final route = await _api.reroute(
          currentLat: _position.latitude,
          currentLng: _position.longitude,
          destinationId: widget.poi.id);
      if (route.waypoints.isEmpty) throw StateError('Empty route');
      if (mounted) {
        setState(() {
          _setRoute(route);
          _revision++;
          _status = _mode == GuidanceMode.ar
              ? 'Route updated. Scan the ground to realign.'
              : 'Route updated from your GPS position.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
            () => _status = 'Reroute failed. Retrying on the next GPS update.');
      }
    } finally {
      if (mounted) setState(() => _rerouting = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    setState(() {
      _foreground = state == AppLifecycleState.resumed;
      if (_foreground) {
        _revision++;
      } else {
        _sensors.reset();
        _heading = null;
        _headingAt = null;
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cameraYaw.dispose();
    _sensorFreshness?.cancel();
    _gps?.cancel();
    _compass?.cancel();
    super.dispose();
  }

  Widget _routeMap() => CampusRouteMinimap(
      user: _user, destination: _arrivalPoint, waypoints: _route.waypoints);

  Widget _glass(Widget child) => ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
          child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                  color: const Color(0xAA44002D),
                  border: Border.all(color: const Color(0xFFFFB300)),
                  borderRadius: BorderRadius.circular(16)),
              child: child)));
  Widget _targetHud(Widget child) => Stack(children: [
        _glass(child),
        for (final corner in [
          (true, true, '\u250c'),
          (false, true, '\u2510'),
          (true, false, '\u2514'),
          (false, false, '\u2518')
        ])
          Positioned(
              left: corner.$1 ? 4 : null,
              right: corner.$1 ? null : 4,
              top: corner.$2 ? 1 : null,
              bottom: corner.$2 ? null : 1,
              child: IgnorePointer(
                  child: Text(corner.$3,
                      style: const TextStyle(
                          color: Color(0xFFFFB300), fontSize: 18, height: 1)))),
      ]);
  @override
  Widget build(BuildContext context) => Scaffold(
      backgroundColor: Colors.black,
      body: Stack(fit: StackFit.expand, children: [
        if (_mode == GuidanceMode.ar && _arReady && _foreground)
          NativeArScene(
              key: _nativeKey,
              position: _position,
              nextPoint: _arrived || _locationError ? null : _progress.nextPoint,
              segmentStart: _progress.segmentStart,
              destination: _arrivalPoint,
              recalibration: _revision,
              guidanceWarning: _cameraWarning,
              deviceHeading: _cameraWarning == null ? _heading : null,
              arrived: _arrived,
              onFrame: (frame) {
                if (_switchingView || _mode != GuidanceMode.ar) return;
                if (frame['error'] == true) {
                  _arReady = false;
                  _selectMode(GuidanceMode.camera,
                      notice: 'AR unavailable. Continuing with Camera view.');
                  return;
                }
                final status = frame['status'] as String?;
                if (mounted && status != null && status != _status) {
                  setState(() => _status = status);
                }
              })
        else if (_mode == GuidanceMode.camera)
          ValueListenableBuilder<double>(
              valueListenable: _cameraYaw,
              builder: (context, yaw, child) => CameraGuidanceView(
                  key: _cameraKey,
                  yaw: yaw,
                   warning: _cameraWarning,
                  arrived: _arrived,
                  onStatus: (status) {
                    if (mounted) setState(() => _status = status);
                  },
                  onMap: () => _selectMode(GuidanceMode.map)))
        else if (_mode == GuidanceMode.map)
          _routeMap()
        else
          const SizedBox(),
        Positioned(
            top: 50,
            left: 16,
            right: _mode == GuidanceMode.map ? 16 : 168,
            child: _targetHud(Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_arrived ? 'YOU HAVE ARRIVED' : widget.poi.name,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Colors.white, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Text('${_progress.remainingMeters.round()} m remaining',
                      style: const TextStyle(
                          color: Color(0xFFFFB300),
                          fontWeight: FontWeight.bold)),
                  if (_rerouting)
                    const LinearProgressIndicator(color: Color(0xFFFFB300)),
                ]))),
        if (_mode != GuidanceMode.map)
          Positioned(
              top: 50,
              right: 16,
              width: 140,
              height: 140,
              child: Container(
                  decoration: BoxDecoration(
                      border:
                          Border.all(color: const Color(0xFFFFB300), width: 2),
                      borderRadius: BorderRadius.circular(16)),
                  child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: _routeMap()))),
        Positioned(
            left: 16,
            right: 16,
            bottom: 28,
            child: SafeArea(
                child: _glass(Column(mainAxisSize: MainAxisSize.min, children: [
               Text(_arrived
                       ? 'YOU HAVE ARRIVED'
                       : _progress.instruction,
                  style: const TextStyle(color: Colors.white)),
              Text(_status,
                  style:
                      const TextStyle(color: Color(0xFFFFB300), fontSize: 12)),
              NavigationModePicker(
                  mode: _mode,
                  arAvailable: _arReady,
                  onChanged: _switchingView ? (_) {} : _selectMode),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Exit',
                        style: TextStyle(color: Colors.white))),
                if (_mode == GuidanceMode.ar)
                  TextButton(
                      onPressed: () => setState(() => _revision++),
                      child: const Text('Realign AR',
                          style: TextStyle(color: Color(0xFFFFB300))))
              ]),
            ])))),
      ]));
}
