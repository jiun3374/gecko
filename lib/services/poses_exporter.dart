// lib/services/poses_exporter.dart
import 'dart:convert';
import 'dart:io';

import '../core/utils/file_name.dart';
import '../models/photo.dart';
import 'ar_capture/pose_math.dart';

/// 사진 포즈를 서버용 poses.json으로 만든다.
/// frame 항목은 서버 cameras.json과 같은 키 + segment, timestamp_ns.
/// 회전은 OpenCV camera-to-world로 한 번만 변환한다(서버는 변환 없이 사용).
class PosesExporter {
  static const fileName = 'poses.json';

  static Map<String, dynamic>? build(List<Photo> photos) {
    final posed = photos.where((p) => p.pose != null).toList();
    if (posed.isEmpty) return null;
    return {
      'version': 1,
      'source': 'arcore',
      'convention': 'opencv_c2w',
      'units': 'meters',
      'frames': [
        for (var i = 0; i < posed.length; i++)
          {
            'id': i,
            // 업로드 순번(전체 사진 목록 기준). 서버가 파일 이름을 순번으로 바꿔도 짝지을 수 있게.
            'upload_index': photos.indexOf(posed[i]),
            'file_name': fileNameOf(posed[i].filePath),
            'width': posed[i].pose!.width,
            'height': posed[i].pose!.height,
            'position': posed[i].pose!.position,
            'rotation': glToCvRotation(quatToMatrix(posed[i].pose!.rotation)),
            'fx': posed[i].pose!.fx,
            'fy': posed[i].pose!.fy,
            'cx': posed[i].pose!.cx,
            'cy': posed[i].pose!.cy,
            'segment': posed[i].pose!.segment,
            'timestamp_ns': posed[i].pose!.timestampNs,
          },
      ],
    };
  }

  /// [dir]/poses.json에 쓰고 경로를 돌려준다. 포즈가 없으면 null.
  static Future<String?> write(List<Photo> photos, Directory dir) async {
    final data = build(photos);
    if (data == null) return null;
    if (!await dir.exists()) await dir.create(recursive: true);
    final file = File('${dir.path}/$fileName');
    await file.writeAsString(jsonEncode(data));
    return file.path;
  }
}
