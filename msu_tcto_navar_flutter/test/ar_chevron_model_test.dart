import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:msu_tcto_navar_flutter/services/ar_chevron_model.dart';

void main() {
  test('the red walkway marker is wider than it is tall and faces forward', () {
    final face = arWalkwayModel.primitives.first;
    final vertices = face['positions'] as Float32List;
    final points = [
      for (var i = 0; i < vertices.length; i += 3)
        (x: vertices[i], y: vertices[i + 1], z: vertices[i + 2]),
    ];
    expect((face['color'] as List<double>).first, 1);
    expect(points.every((point) => point.y.abs() < .12), isTrue);
    expect(points.any((point) => point.x > .6 && point.z > .2), isTrue);
    expect(points.any((point) => point.x < -.6 && point.z > .2), isTrue);
    final tip = points.reduce((a, b) => a.z < b.z ? a : b);
    expect(tip.z, lessThan(-.25));
    expect(tip.x, 0);
  });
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
