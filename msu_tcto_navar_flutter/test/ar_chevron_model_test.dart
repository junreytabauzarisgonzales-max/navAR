import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:msu_tcto_navar_flutter/services/ar_chevron_model.dart';

void main() {
  test('the 3D AR chevron has an upright tip and two rear arms', () {
    final points = arChevronModel.primitives.expand((part) sync* {
      final vertices = part['positions'] as Float32List;
      final normals = part['normals'] as Float32List;
      expect(normals, hasLength(vertices.length));
      expect(normals.every((value) => value.isFinite), isTrue);
      for (var i = 0; i < vertices.length; i += 3) {
        yield (x: vertices[i], y: vertices[i + 1], z: vertices[i + 2]);
      }
    }).toList();

    final tip = points.reduce((a, b) => a.z < b.z ? a : b);
    expect(tip.z, lessThan(-.3));
    expect(tip.y, 0);
    expect(points.any((p) => p.y > .35 && p.z > .2), isTrue);
    expect(points.any((p) => p.y < -.35 && p.z > .2), isTrue);
    expect(points.any((p) => p.x > .1), isTrue);
    expect(points.any((p) => p.x < -.1), isTrue);
  });
}
