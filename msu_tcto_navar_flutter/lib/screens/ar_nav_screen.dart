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
import '../services/route_start_location.dart';
import '../widgets/native_ar_scene.dart';
import '../widgets/camera_guidance_view.dart';
import '../widgets/campus_route_minimap.dart';
import '../widgets/navigation_mode_picker.dart';
import '../widgets/route_following_map.dart';
import 'destination_details_screen.dart';

class ArNavScreen extends StatefulWidget {
  const ArNavScreen(
      {super.key,
       required this.poi,
       this.api});
  final Poi poi;
  final ApiService? api;
  @override
  State<ArNavScreen> createState() => _ArNavScreenState();
}

class _ArNavScreenState extends State<ArNavScreen> with WidgetsBindingObserver {
  late final _api = widget.api ?? ApiService();
  final _sensors = NavigationSensorFusion();
  final _cameraKey = GlobalKey<CameraGuidanceViewState>();
  final _nativeKey = GlobalKey<NativeArSceneState>();
  bool _switchingView = false;
  Position? _position;
  RouteModel? _route;
  NavigationProgress? _progress;
  RouteLocationMatcher? _matcher;
  List<RouteModel> _options = const [];
  bool _locating = false, _loadingRoutes = false;
  String? _routeError;
  Position? _lastRouteStart;
  DateTime? _lastRouteSearch;
  StreamSubscription<Position>? _gps;
  StreamSubscription<CompassEvent>? _compass;
  double? _heading;
  final _cameraYaw = ValueNotifier<double>(0);
  bool _rerouting = false, _foreground = true;
  bool _arReady = false;
  bool _modeChosen = false;
  GuidanceMode _mode = GuidanceMode.map;
  DateTime? _headingAt;
  Timer? _sensorFreshness;
  bool _locationError = false;
  bool _offWalkway = false;
  DateTime? _lastReroute;
  int _revision = 0;
  String _status = 'Getting your location…';
  LatLng? get _user => _coordinates(_position);
  LatLng get _arrivalPoint => _route?.arrivalPoint ?? widget.poi.position;
  static LatLng? _coordinates(Position? position) => position == null
      ? null
      : LatLng(position.latitude, position.longitude);
  String get _arrivalMessage {
    final poi = widget.poi;
    final details = [poi.floor, poi.indoorDirections]
        .where((part) => part.trim().isNotEmpty).join(' · ');
    return details.isEmpty
        ? 'You have arrived.'
        : 'You’ve reached ${poi.building}. Inside: $details';
  }
  void _updateDestinationYaw() {
    final user = _user;
    final heading = _heading;
    if (user != null && heading != null) {
      _cameraYaw.value = relativeYaw(
          const Distance().bearing(user, _arrivalPoint), heading);
    }
  }

  bool get _arrived => _progress?.arrived == true && _hasUsableLocation && !_offWalkway;
  bool get _hasUsableLocation {
    final position = _position;
    return !_locationError && position != null && isUsableRoutePosition(position);
  }
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_startSession());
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
      _updateDestinationYaw();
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
  }

  Future<void> _startSession() async {
    // Show the guidance screen first and sequence the two permission prompts.
    try {
      await _prepareAr();
    } catch (_) {
      if (mounted) setState(() => _status = 'AR unavailable. Continuing with the map.');
    } finally {
      if (mounted) await _startLocation();
    }
  }

  Future<void> _startLocation() async {
    if (_locating) return;
    setState(() {
      _locating = true;
      _locationError = false;
    });
    try {
      await ensureRouteLocationPermission();
      await _gps?.cancel();
      if (!mounted) return;
      _gps = Geolocator.getPositionStream(
          locationSettings: const LocationSettings(accuracy: LocationAccuracy.high))
          .listen(_onPosition, onError: (Object error) {
        if (mounted) setState(() => _locationError = true);
      });
      final cached = await cachedRouteStartLocation(allowApproximate: true);
      if (cached != null && mounted) _onPosition(cached);
    } catch (_) {
      if (mounted) setState(() => _locationError = true);
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  String? get _positionWarning {
    final position = _position;
    final user = _user;
    if (_locationError) return 'Turn on precise location, then tap Retry GPS.';
    if (position == null || user == null || !isFreshLocation(position)) {
      return 'Finding your location. Step outside for a clearer GPS signal.';
    }
    if (!canShowDirection(position, const Distance()(user, _arrivalPoint))) {
      return 'GPS is too uncertain here. Try an open area or check Map view.';
    }
    return null;
  }

  double? get _freshHeading => _headingAt != null &&
          DateTime.now().difference(_headingAt!).inSeconds <= 5
      ? _heading
      : null;

  String? get _cameraWarning => _positionWarning ?? (_freshHeading == null
      ? 'Hold the phone upright and away from metal to get your heading.'
      : null);

  Future<void> _prepareAr() async {
    final availability = await NavigationCapabilities.checkAr();
    if (!mounted) return;
    final ready = availability == ArAvailability.installed;
    setState(() {
      _arReady = ready;
      if (!ready && _mode == GuidanceMode.map) {
        _status = 'Follow the campus walkway on the map.';
      }
    });
    if (ready && !_modeChosen) await _selectMode(GuidanceMode.ar);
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
                 ? 'Look along the path. Move slowly to let AR find the ground.'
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
    final progress = NavigationProgress(route);
    final position = _position;
    if (position != null) progress.update(_coordinates(position)!, position.accuracy);
    _progress = progress;
    _refreshActiveRoute();
    _offWalkway = false;
    if (position != null) _updateWalkwayStatus(position);
    _updateDestinationYaw();
  }

  RouteLocationMatch _updateWalkwayStatus(Position position) {
    final match = _matcher!.match(_coordinates(position)!, position.accuracy,
        position.timestamp, now: DateTime.now(), expectedSegment: 0);
    if (match.reliable) {
      // Hysteresis avoids switching back and forth with small GPS changes.
      _offWalkway = match.distanceToRoute > (_offWalkway ? 8 : 15);
    }
    return match;
  }

  void _refreshActiveRoute() {
    final points = _route!.waypoints;
    _matcher = RouteLocationMatcher(points
        .skip((_progress!.nextWaypoint - 1).clamp(0, points.length))
        .toList());
  }

  void _onPosition(Position sample) {
    if (!mounted || !_foreground) return;
    final position = _sensors.updatePosition(sample);
    if (position == null) return;
    final progress = _progress;
    final previousWaypoint = progress?.nextWaypoint;
    setState(() {
      _position = position;
      FlutterCompass.updateLocation(position.latitude, position.longitude,
          altitude: position.altitude);
      _locationError = false;
      if (progress != null && isUsableRoutePosition(position)) {
        progress.update(_coordinates(position)!, position.accuracy);
        if (previousWaypoint != progress.nextWaypoint) _refreshActiveRoute();
      }
      if (_matcher != null) _updateWalkwayStatus(position);
    });
    _updateDestinationYaw();
    if (progress == null) {
      unawaited(_findRoutes());
      return;
    }
    if (!_arrived && _offWalkway && _hasUsableLocation) _reroute();
  }

  Future<void> _findRoutes({bool force = false, bool applyShortest = true}) async {
    final position = _position;
    if (!_hasUsableLocation || position == null || _loadingRoutes) return;
    final now = DateTime.now();
    final previous = _lastRouteStart;
    if (!force && previous != null &&
        (now.difference(_lastRouteSearch!).inSeconds < 5 ||
            const Distance()(_coordinates(previous)!, _coordinates(position)!) < 10)) {
      return;
    }
    _lastRouteStart = position;
    _lastRouteSearch = now;
    setState(() {
      _loadingRoutes = true;
      _routeError = null;
    });
    try {
      final options = (await _api.getRouteOptions(
              startLat: position.latitude,
              startLng: position.longitude,
              destinationId: widget.poi.id))
          .where((route) => route.waypoints.isNotEmpty)
          .toList()
        ..sort((a, b) => a.totalDistanceMeters.compareTo(b.totalDistanceMeters));
      if (options.isEmpty) throw StateError('No mapped walking route found.');
      if (!mounted) return;
      setState(() {
        _options = options;
        if (applyShortest) _setRoute(options.first);
      });
    } catch (e) {
      if (mounted) {
        setState(() => _routeError = switch (e) {
          StateError(:final message) => message.toString(),
          ApiException() => e.toString(),
          _ => 'Unable to find a walking route. Try again.',
        });
      }
    } finally {
      if (mounted) setState(() => _loadingRoutes = false);
    }
  }

  Future<void> _reroute() async {
    final position = _position;
    final routeKey = _route?.routeKey;
    if (!_hasUsableLocation || position == null || _loadingRoutes || _rerouting ||
        (_lastReroute != null &&
            DateTime.now().difference(_lastReroute!).inSeconds < 10)) {
      return;
    }
    _lastReroute = DateTime.now();
    setState(() => _rerouting = true);
    try {
      final route = await _api.reroute(
          currentLat: position.latitude,
          currentLng: position.longitude,
          destinationId: widget.poi.id,
          routeKey: routeKey);
      if (route.waypoints.isEmpty) throw StateError('Empty route');
      if (mounted) {
        setState(() {
          _setRoute(route);
          _status = 'Route updated from your GPS position.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() => _status = error is ApiException
            ? error.toString()
            : 'Unable to recalculate. Follow the selected walkway.');
      }
    } finally {
      if (mounted) setState(() => _rerouting = false);
    }
  }

  Future<void> _chooseRoute() async {
    if (_rerouting || _loadingRoutes || !_hasUsableLocation) return;
    final user = _user;
    final offeredFrom = _options.isEmpty ? null : _options.first.waypoints.first;
    if (user != null && offeredFrom != null &&
        const Distance()(user, offeredFrom) > 12) {
      await _findRoutes(force: true, applyShortest: false);
      if (!mounted || _routeError != null || !_hasUsableLocation) return;
    }
    if (!mounted || _options.isEmpty) return;
    final selected = await showModalBottomSheet<RouteModel>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          const ListTile(title: Text('Choose a walking route')),
          for (final (index, route) in _options.indexed)
            ListTile(
              selected: identical(route, _route) ||
                  (route.routeKey != null && route.routeKey == _route?.routeKey),
              leading: const Icon(Icons.alt_route),
              title: Text(route.routeLabel ?? 'Campus walkway'),
              subtitle: Text('${route.totalDistanceMeters.round()} m'
                  '${_options.length > 1 && index == 0 ? ' · Shortest' : ''}'),
              onTap: () => Navigator.of(context).pop(route),
            ),
        ]),
      ),
    );
    if (mounted && selected != null && !_rerouting &&
        _hasUsableLocation && !identical(selected, _route)) {
      setState(() => _setRoute(selected));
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
      user: _user, destination: _arrivalPoint,
      showBaseMap: _api.useOnlineMapTilesFor(widget.poi.id),
      waypoints: _route?.waypoints ?? const []);

  String get _guidanceMessage {
    if (_arrived) return _arrivalMessage;
    if (_progress == null || _offWalkway) {
      return _positionWarning == null
          ? 'Direction to destination only. Stay on pedestrian paths.'
          : 'Waiting for your location…';
    }
    return _mode == GuidanceMode.camera
        ? 'Use the mini-map to follow the walkway.'
        : _progress!.instruction;
  }

  String get _guidanceStatus {
    if (_locationError) return 'GPS unavailable. Check location settings.';
    if (_loadingRoutes) return 'Finding walking routes…';
    if (_routeError != null) return _routeError!;
    if (!_hasUsableLocation && _positionWarning == null) {
      return 'Approximate direction · GPS ±${_position!.accuracy.round()} m';
    }
    if (_route == null && _mode == GuidanceMode.map) {
      return 'The pin shows the destination entrance.';
    }
    return _status;
  }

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
  Widget build(BuildContext context) {
    final position = _position;
    final route = _route;
    final progress = _progress;
    final top = MediaQuery.paddingOf(context).top + 12;
    final mapWidth = (MediaQuery.sizeOf(context).width * .29).clamp(84.0, 140.0);
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(fit: StackFit.expand, children: [
        if (_mode == GuidanceMode.ar && _arReady && _foreground)
          NativeArScene(
              key: _nativeKey,
               position: position,
               nextPoint: _arrived || !_hasUsableLocation || _offWalkway ? null : progress?.nextPoint,
               segmentStart: progress?.segmentStart,
                followingPoint: progress?.followingPoint,
                upcomingWaypoints: route == null || progress == null
                    ? const []
                    : route.waypoints.skip(progress.nextWaypoint + 1).take(10).toList(),
               onMappedSegment: route != null && _hasUsableLocation && !_offWalkway &&
                   (!route.hasApproach || (progress?.nextWaypoint ?? 0) > 1),
              destination: _arrivalPoint,
              recalibration: _revision,
               guidanceWarning: _positionWarning,
               deviceHeading: _positionWarning == null ? _freshHeading : null,
              arrived: _arrived,
              onFrame: (frame) {
                if (_switchingView || _mode != GuidanceMode.ar) return;
                if (frame['error'] == true) {
                  _arReady = false;
                   _selectMode(GuidanceMode.map,
                       notice: 'AR unavailable. Continuing with the map.');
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
                  destinationCompass: true,
                  onStatus: (status) {
                    if (mounted) setState(() => _status = status);
                  },
                  onMap: () => _selectMode(GuidanceMode.map)))
        else if (_mode == GuidanceMode.map)
          if (route != null && position != null && progress != null)
            RouteFollowingMap(
                showBaseMap: _api.useOnlineMapTilesFor(widget.poi.id),
               route: route,
               position: position,
               destination: _arrivalPoint,
               nextWaypoint: progress.nextWaypoint,
              onRecalculate: _reroute,
              remainingOnly: true,
              locationError: _locationError,
              recalculating: _rerouting,
               overlayPadding: const EdgeInsets.fromLTRB(16, 158, 16, 214))
          else
            _routeMap()
        else
          const SizedBox(),
        Positioned(
             top: top,
             left: 16,
             right: 16,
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
                   if (progress != null)
                     Text('${progress.remainingMeters.round()} m remaining',
                         style: const TextStyle(
                             color: Color(0xFFFFB300),
                             fontWeight: FontWeight.bold)),
                   if (_rerouting || _loadingRoutes)
                    const LinearProgressIndicator(color: Color(0xFFFFB300)),
                ]))),
        if (_mode != GuidanceMode.map)
          Positioned(
               top: top + 88,
               right: 16,
               width: mapWidth,
               height: mapWidth,
              child: Container(
                  decoration: BoxDecoration(
                      border:
                          Border.all(color: const Color(0xFFFFB300), width: 2),
                      borderRadius: BorderRadius.circular(16)),
                  child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                        child: Semantics(
                            button: true,
                            label: 'Open full map',
                            child: GestureDetector(
                                onTap: () {
                                  _modeChosen = true;
                                  _selectMode(GuidanceMode.map);
                                },
                                child: _routeMap()))))),
        Positioned(
            left: 16,
            right: 16,
            bottom: 28,
            child: SafeArea(
                child: _glass(Column(mainAxisSize: MainAxisSize.min, children: [
                Text(_guidanceMessage,
                   style: const TextStyle(color: Colors.white)),
               Text(_guidanceStatus,
                  style:
                      const TextStyle(color: Color(0xFFFFB300), fontSize: 12)),
              NavigationModePicker(
                  mode: _mode,
                  arAvailable: _arReady,
                   onChanged: (mode) {
                     if (_switchingView) return;
                     _modeChosen = true;
                     _selectMode(mode);
                   }),
               Wrap(alignment: WrapAlignment.spaceBetween, children: [
                 TextButton.icon(
                     onPressed: () => Navigator.pop(context),
                     icon: const Icon(Icons.close, size: 16, color: Colors.white),
                     label: const Text('Exit', style: TextStyle(color: Colors.white))),
                 if (_mode != GuidanceMode.map)
                   TextButton.icon(
                       onPressed: () {
                         _modeChosen = true;
                         _selectMode(GuidanceMode.map);
                       },
                       icon: const Icon(Icons.map_outlined, size: 16, color: Colors.white),
                       label: const Text('Map', style: TextStyle(color: Colors.white))),
                 TextButton.icon(
                     onPressed: () => showModalBottomSheet<void>(
                         context: context,
                         showDragHandle: true,
                         isScrollControlled: true,
                         builder: (_) => FractionallySizedBox(
                             heightFactor: .72,
                             child: DestinationDetailsScreen(
                                 poi: widget.poi, api: _api, informationOnly: true))),
                     icon: const Icon(Icons.info_outline, size: 16, color: Colors.white),
                     label: const Text('Information', style: TextStyle(color: Colors.white))),
                 if (_locationError)
                   TextButton(
                       onPressed: _locating ? null : _startLocation,
                       child: const Text('Retry GPS'))
                 else if (_options.length > 1)
                   TextButton(onPressed: _hasUsableLocation ? _chooseRoute : null,
                       child: const Text('Route options'))
                 else if (_routeError != null)
                   TextButton(
                       onPressed: _hasUsableLocation
                           ? () => _findRoutes(force: true)
                           : null,
                       child: const Text('Retry route')),
                if (_mode == GuidanceMode.ar)
                  TextButton(
                      onPressed: () => setState(() => _revision++),
                      child: const Text('Realign AR',
                          style: TextStyle(color: Color(0xFFFFB300))))
              ]),
            ])))),
       ]));
  }
}
