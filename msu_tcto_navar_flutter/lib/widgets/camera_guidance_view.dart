import 'dart:async';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'camera_model_arrow.dart';
import 'ar_chevron_overlay.dart';

/// Camera-only guidance; no ARCore session or ground-plane anchors required.
class CameraGuidanceView extends StatefulWidget {
  const CameraGuidanceView(
      {super.key,
      required this.yaw,
      required this.warning,
      required this.arrived,
      required this.onStatus,
      required this.onMap,
      this.destinationCompass = false});
  final double yaw;
  final String? warning;
  final bool arrived;
  final ValueChanged<String> onStatus;
  final VoidCallback onMap;
  final bool destinationCompass;
  @override
  State<CameraGuidanceView> createState() => CameraGuidanceViewState();
}

class CameraGuidanceViewState extends State<CameraGuidanceView>
    with WidgetsBindingObserver {
  CameraController? _camera;
  Future<void> _operation = Future.value();
  bool _active = true;
  bool _closed = false;
  String? _error;
  int _request = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _restart();
  }

  void _restart() {
    final request = ++_request;
    _operation = _operation.then((_) async {
      final old = _camera;
      _camera = null;
      if (mounted) setState(() => _error = null);
      await old?.dispose();
      if (!mounted || !_active || request != _request) return;
      CameraController? pending;
      try {
        final cameras = await availableCameras();
        if (cameras.isEmpty) throw StateError('No camera available');
        if (!mounted || !_active || request != _request) return;
        final description = cameras.firstWhere(
            (c) => c.lensDirection == CameraLensDirection.back,
            orElse: () => cameras.first);
        pending = CameraController(description, ResolutionPreset.medium,
            enableAudio: false);
        await pending.initialize();
        if (!mounted || !_active || request != _request) {
          await pending.dispose();
          return;
        }
        setState(() => _camera = pending);
         widget.onStatus(widget.destinationCompass
             ? 'The arrow points to the entrance. Follow the mini-map for walkways.'
             : 'Camera guidance uses GPS and compass. Follow the mini-map at corners.');
      } catch (_) {
        await pending?.dispose();
        if (mounted && request == _request) {
          setState(() => _error =
              'Camera unavailable. Allow camera access in Settings, or use Map view.');
          widget.onStatus(_error!);
        }
      }
    });
  }

  Future<void> close() {
    _closed = true;
    _active = false;
    _restart();
    return _operation;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = !_closed && state == AppLifecycleState.resumed;
    _restart();
  }

  @override
  void dispose() {
    _active = false;
    ++_request;
    WidgetsBinding.instance.removeObserver(this);
    _operation = _operation.then((_) async {
      await _camera?.dispose();
      _camera = null;
    });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    return Stack(fit: StackFit.expand, children: [
      if (camera != null && camera.value.isInitialized)
        Center(
            child: SizedBox.expand(
                child: FittedBox(
                    fit: BoxFit.cover,
                    child: SizedBox(
                        width: camera.value.previewSize!.height,
                        height: camera.value.previewSize!.width,
                        child: CameraPreview(camera)))))
      else
        Center(
            child: _error == null
                ? const CircularProgressIndicator()
                : Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(_error!,
                          style: const TextStyle(color: Colors.white),
                          textAlign: TextAlign.center),
                      TextButton(
                          onPressed: _restart,
                          child: const Text('Retry camera')),
                      TextButton(
                          onPressed: widget.onMap,
                          child: const Text('Use Map view')),
                    ]))),
      if (camera != null && camera.value.isInitialized)
        Positioned.fill(
            top: 205,
            bottom: 170,
            child: CameraGuidanceOverlay(
                 yaw: widget.yaw,
                 directionCue: widget.destinationCompass
                     ? ArChevronOverlay(yaw: widget.yaw, destinationCompass: true)
                     : null,
                warning: widget.warning,
                arrived: widget.arrived)),
    ]);
  }
}

class CameraGuidanceOverlay extends StatelessWidget {
  const CameraGuidanceOverlay(
      {super.key,
      required this.yaw,
      required this.warning,
      required this.arrived,
      this.directionCue});
  final double yaw;
  final String? warning;
  final bool arrived;
  final Widget? directionCue;
  @override
  Widget build(BuildContext context) => Center(
      child: arrived
          ? const Text('YOU HAVE ARRIVED',
              style: TextStyle(
                  color: Color(0xFFFFB300),
                  fontWeight: FontWeight.bold,
                  fontSize: 24))
          : warning != null
              ? Container(
                  padding: const EdgeInsets.all(16),
                  color: Colors.black54,
                  child: Text(warning!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white)))
              : FittedBox(
                  fit: BoxFit.scaleDown,
                  child: directionCue ?? CameraModelArrow(yaw: yaw)));
}
