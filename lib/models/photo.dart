import 'capture_pose.dart';

class Photo {
  final String id;
  final String scanId;
  final String filePath;
  final DateTime capturedAt;

  /// AR 촬영일 때만 존재. 옛 데이터·영상 프레임은 null.
  final CapturePose? pose;

  /// 촬영 직후 계산한 선명도(라플라시안 분산). AR 촬영일 때만 존재.
  final double? sharpness;

  Photo({
    required this.id,
    required this.scanId,
    required this.filePath,
    required this.capturedAt,
    this.pose,
    this.sharpness,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'scanId': scanId,
        'filePath': filePath,
        'capturedAt': capturedAt.toIso8601String(),
        if (pose != null) 'pose': pose!.toJson(),
        if (sharpness != null) 'sharpness': sharpness,
      };

  factory Photo.fromJson(Map<String, dynamic> json) => Photo(
        id: json['id'] as String,
        scanId: json['scanId'] as String,
        filePath: json['filePath'] as String,
        capturedAt: DateTime.parse(json['capturedAt'] as String),
        pose: json['pose'] is Map
            ? CapturePose.fromJson(
                Map<String, dynamic>.from(json['pose'] as Map))
            : null,
        sharpness: (json['sharpness'] as num?)?.toDouble(),
      );
}
