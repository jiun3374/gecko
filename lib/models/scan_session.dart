import 'scan_status.dart';

class ScanSession {
  final String id;
  final String name;
  final DateTime createdAt;
  ScanStatus status;
  int photoCount;
  String? thumbnailPath;

  ScanSession({
    required this.id,
    required this.name,
    required this.createdAt,
    this.status = ScanStatus.created,
    this.photoCount = 0,
    this.thumbnailPath,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'createdAt': createdAt.toIso8601String(),
        'status': status.name,
        'photoCount': photoCount,
        'thumbnailPath': thumbnailPath,
      };

  factory ScanSession.fromJson(Map<String, dynamic> json) => ScanSession(
        id: json['id'] as String,
        name: json['name'] as String,
        createdAt: DateTime.parse(json['createdAt'] as String),
        status: ScanStatus.values.firstWhere(
          (s) => s.name == json['status'],
          orElse: () => ScanStatus.created,
        ),
        photoCount: json['photoCount'] as int? ?? 0,
        thumbnailPath: json['thumbnailPath'] as String?,
      );
}
