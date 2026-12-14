import 'dart:math' as math;
import 'dart:typed_data';

import 'ar_model.dart';

typedef _Vertex = ({double x, double y, double z});

/// An upright `<` extruded sideways. The tip faces -Z, the same local forward
/// axis used by the route bearings in ARCore and ARKit. Dimensions are metres.
final ArModel arChevronModel = _buildChevron();

ArModel _buildChevron() {
  const outline = [
    (0.0, -.34), // Tip
    (.39, .25), // Upper arm
    (.24, .34),
    (0.0, -.02), // Inner notch
    (-.24, .34),
    (-.39, .25), // Lower arm
  ];
  const faceTriangles = [(0, 1, 3), (1, 2, 3), (0, 3, 5), (3, 4, 5)];
  const halfDepth = .14;
  _Vertex vertex(int i, double x) => (x: x, y: outline[i].$1, z: outline[i].$2);

  final faces = _MeshPart();
  final sides = _MeshPart();
  for (final (a, b, c) in faceTriangles) {
    faces.triangle(vertex(a, halfDepth), vertex(b, halfDepth), vertex(c, halfDepth));
    faces.triangle(vertex(c, -halfDepth), vertex(b, -halfDepth), vertex(a, -halfDepth));
  }
  for (var i = 0; i < outline.length; i++) {
    final j = (i + 1) % outline.length;
    final a = vertex(j, halfDepth);
    final b = vertex(i, halfDepth);
    final c = vertex(i, -halfDepth);
    final d = vertex(j, -halfDepth);
    sides.triangle(a, b, c);
    sides.triangle(a, c, d);
  }
  return ArModel([
    faces.primitive([.47, 1, .24, 1]),
    sides.primitive([.16, .77, .14, 1]),
  ]);
}

class _MeshPart {
  final positions = <double>[];
  final normals = <double>[];

  void triangle(_Vertex a, _Vertex b, _Vertex c) {
    final (ux, uy, uz) = (b.x - a.x, b.y - a.y, b.z - a.z);
    final (vx, vy, vz) = (c.x - a.x, c.y - a.y, c.z - a.z);
    final (nx, ny, nz) = (uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx);
    final length = math.sqrt(nx * nx + ny * ny + nz * nz);
    for (final p in [a, b, c]) {
      positions.addAll([p.x, p.y, p.z]);
      normals.addAll([nx / length, ny / length, nz / length]);
    }
  }

  Map<String, dynamic> primitive(List<double> color) => {
        'positions': Float32List.fromList(positions),
        'normals': Float32List.fromList(normals),
        'color': color,
      };
}
