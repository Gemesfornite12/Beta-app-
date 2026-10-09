import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediapipe_face_tracker/mediapipe_face_tracker.dart';
import 'package:omnistudio_flutter_prototype/main.dart';

void main() {
  test('rotates normalized face points clockwise for all right-angle orientations', () {
    expect(rotateNormalizedPoint(const Offset(.2, .3), 0), const Offset(.2, .3));
    expect(rotateNormalizedPoint(const Offset(.2, .3), 90), const Offset(.7, .2));
    expect(rotateNormalizedPoint(const Offset(.2, .3), 180), const Offset(.8, .7));
    expect(rotateNormalizedPoint(const Offset(.2, .3), 270), const Offset(.3, .8));
  });

  test('maps points through front-camera mirroring and center-crop preview geometry', () {
    final point = const FacePoint(.25, .5);
    expect(mapFacePoint(point, const Size(200, 100), const Size(100, 100), mirrored: false),
        const Offset(0, 50));
    expect(mapFacePoint(point, const Size(200, 100), const Size(100, 100), mirrored: true),
        const Offset(100, 50));
  });

  test('accounts for 90 degree rotation before camera preview mapping', () {
    final point = const FacePoint(.2, .3);
    final mapped = mapFacePoint(point, const Size(200, 100), const Size(100, 200),
        mirrored: false, rotationDegrees: 90);
    expect(mapped.dx, closeTo(70, 0.001));
    expect(mapped.dy, closeTo(40, 0.001));
  });

  test('parses only landmark coordinates and frame metadata from native events', () {
    final parsed = FaceTrackingResult.fromMap({
      'width': 720,
      'height': 1280,
      'mirrored': true,
      'faces': [
        [
          [.1, .2, -.05],
          [.3, .4, 0],
        ],
      ],
    });
    expect(parsed.width, 720);
    expect(parsed.height, 1280);
    expect(parsed.mirrored, isTrue);
    expect(parsed.faces, hasLength(1));
    expect(parsed.faces.single.first.x, .1);
    expect(parsed.faces.single.first.y, .2);
    expect(parsed.faces.single.first.z, -.05);
  });
}
