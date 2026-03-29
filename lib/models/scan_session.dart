import 'scan_status.dart';

class ScanSession {
  final String id;
  final String name;
  final DateTime createdAt;
  ScanStatus status;
  int photoCount;
  String? thumbnailPath;
  String? videoPath;
  String? serverId;
  String? modelPath;
  double uploadProgress;
  double processingProgress;
  String? processingStage;
  String? errorMessage;

  ScanSession({
    required this.id,
    required this.name,
    required this.createdAt,
    this.status = ScanStatus.created,
    this.photoCount = 0,
    this.thumbnailPath,
    this.videoPath,
    this.serverId,
    this.modelPath,
    this.uploadProgress = 0.0,
    this.processingProgress = 0.0,
    this.processingStage,
    this.errorMessage,
  });

  bool get hasVideo => videoPath != null;
  bool get hasModel => modelPath != null;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'createdAt': createdAt.toIso8601String(),
        'status': status.name,
        'photoCount': photoCount,
        'thumbnailPath': thumbnailPath,
        'videoPath': videoPath,
        'serverId': serverId,
        'modelPath': modelPath,
        'uploadProgress': uploadProgress,
        'processingProgress': processingProgress,
        'processingStage': processingStage,
        'errorMessage': errorMessage,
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
        videoPath: json['videoPath'] as String?,
        serverId: json['serverId'] as String?,
        modelPath: json['modelPath'] as String?,
        uploadProgress: (json['uploadProgress'] as num?)?.toDouble() ?? 0.0,
        processingProgress:
            (json['processingProgress'] as num?)?.toDouble() ?? 0.0,
        processingStage: json['processingStage'] as String?,
        errorMessage: json['errorMessage'] as String?,
      );
}
