import 'package:flutter/material.dart';

import '../services/ar_chevron_model.dart';
import '../services/ar_guidance_math.dart';
import 'camera_model_arrow.dart';

/// Camera-relative preview of the AR chevrons while they're not in world view.
class ArChevronOverlay extends StatelessWidget {
  const ArChevronOverlay({super.key, required this.yaw, this.destinationCompass = false, this.showTrail = false});

  final double yaw;
  final bool destinationCompass;
  final bool showTrail;

  @override
  Widget build(BuildContext context) {
    final direction = cameraDirection(yaw).label;
    final single = destinationCompass && !showTrail;
    return Semantics(
      label: destinationCompass
          ? 'Direction to destination: $direction'
          : 'AR chevrons toward the next waypoint: $direction',
      excludeSemantics: true,
      child: SizedBox(
        width: 320,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          DecoratedBox(
            decoration: BoxDecoration(
                color: const Color(0xB3121820),
                borderRadius: BorderRadius.circular(20)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              for (var i = 0; i < (single ? 1 : arChevronCount); i++)
                CustomPaint(
                   size: single ? const Size(180, 190) : const Size(74, 84),
                  painter: CameraArrowPainter(arChevronModel, yaw),
                ),
            ]),
          ),
          const SizedBox(height: 8),
          Text(destinationCompass ? '$direction · Direction to destination' : '$direction · next waypoint',
              style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  shadows: [Shadow(color: Colors.black, blurRadius: 8)])),
        ]),
      ),
    );
  }
}
