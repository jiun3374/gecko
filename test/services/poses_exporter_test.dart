// test/services/poses_exporter_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/core/utils/file_name.dart';
import 'package:gecko/models/capture_pose.dart';
import 'package:gecko/models/photo.dart';
import 'package:gecko/services/poses_exporter.dart';

Photo photo(String name, {CapturePose? pose}) => Photo(
  id: name,
  scanId: 's1',
  filePath: '/data/scans/s1/$name',
  capturedAt: DateTime(2026, 9, 27),
  pose: pose,
  sharpness: pose == null ? null : 120,
);

const pose = CapturePose(
  position: [1, 2, 3],
  rotation: [0, 0, 0, 1],
  width: 1920,
  height: 1080,
  fx: 1450,
  fy: 1450,
  cx: 960,
  cy: 540,
  segment: 1,
  timestampNs: 99,
);

void main() {
  test('fileNameOf: / 와 \\ 둘 다', () {
    expect(fileNameOf('/a/b/photo_001.jpg'), 'photo_001.jpg');
    expect(fileNameOf(r'C:\a\photo_002.jpg'), 'photo_002.jpg');
  });

  test('옛 Photo JSON(포즈 없음)도 로드된다', () {
    final old = {
      'id': 'p1',
      'scanId': 's1',
      'filePath': '/x/photo_001.jpg',
      'capturedAt': '2026-06-01T00:00:00.000',
    };
    final p = Photo.fromJson(old);
    expect(p.pose, isNull);
    expect(p.sharpness, isNull);
    expect(p.toJson().containsKey('pose'), isFalse);
  });

  test('Photo JSON 왕복(포즈 포함)', () {
    final back = Photo.fromJson(
      jsonDecode(jsonEncode(photo('photo_001.jpg', pose: pose).toJson()))
          as Map<String, dynamic>,
    );
    expect(back.pose!.fx, 1450);
    expect(back.sharpness, 120);
  });

  test('포즈 없는 사진만 있으면 null', () {
    expect(PosesExporter.build([photo('photo_001.jpg')]), isNull);
  });

  test('frames: 포즈 있는 사진만, cameras.json 키 + OpenCV 회전', () {
    final m =
        PosesExporter.build([
          photo('photo_001.jpg', pose: pose),
          photo('photo_002.jpg'),
          photo('photo_003.jpg', pose: pose),
        ])!;
    expect(m['version'], 1);
    expect(m['source'], 'arcore');
    expect(m['convention'], 'opencv_c2w');
    expect(m['units'], 'meters');
    final frames = m['frames'] as List;
    expect(frames.length, 2);
    final f = frames[1] as Map<String, dynamic>;
    expect(f['id'], 1);
    expect(f['file_name'], 'photo_003.jpg');
    expect(f['upload_index'], isA<int>());
    expect(f['width'], 1920);
    expect(f['position'], [1.0, 2.0, 3.0]);
    // 항등 회전 → diag(1, -1, -1)
    expect((f['rotation'] as List)[1][1], -1.0);
    expect((f['rotation'] as List)[2][2], -1.0);
    expect(f['fx'], 1450.0);
    expect(f['segment'], 1);
    expect(f['timestamp_ns'], 99);
  });

  test('write: 파일을 만들고 경로를 돌려준다', () async {
    final dir = await Directory.systemTemp.createTemp('poses');
    addTearDown(() => dir.delete(recursive: true));
    final path = await PosesExporter.write([
      photo('photo_001.jpg', pose: pose),
    ], dir);
    expect(path, '${dir.path}/poses.json');
    final json = jsonDecode(await File(path!).readAsString());
    expect((json['frames'] as List).length, 1);
    expect(await PosesExporter.write([photo('photo_001.jpg')], dir), isNull);
  });
}
