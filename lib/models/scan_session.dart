import '../models/capture_mode.dart';
import 'scan_status.dart';

class ScanSession {
  final String id;
  final String name;
  final DateTime createdAt;
  final CaptureMode captureMode;
  ScanStatus status;
  int photoCount;
  String? thumbnailPath;
  String? videoPath;
  String? serverId;
  String? modelPath;
  String? camerasPath;
  double uploadProgress;
  double processingProgress;
  String? processingStage;
  String? errorMessage;

  // ── 현장 기록 연결용 태그 (프로젝트에서 시작한 3D 스캔일 때만 세팅) ──
  /// 이 스캔이 속할 현장 id
  String? projectId;
  /// 이 스캔이 속할 공정 id
  String? stageId;
  /// 기록 시점 태그 (RecordPhase.name: before/during/after)
  String? recordPhase;

  /// 새 서버 계약에서 받은 scan_id. 업로드가 끊겼을 때 이어 올리기에 쓴다.
  String? uploadScanId;

  ScanSession({
    required this.id,
    required this.name,
    required this.createdAt,
    this.captureMode = CaptureMode.photo,
    this.status = ScanStatus.created,
    this.photoCount = 0,
    this.thumbnailPath,
    this.videoPath,
    this.serverId,
    this.modelPath,
    this.camerasPath,
    this.uploadProgress = 0.0,
    this.processingProgress = 0.0,
    this.processingStage,
    this.errorMessage,
    this.projectId,
    this.stageId,
    this.recordPhase,
    this.uploadScanId,
  });

  /// 현장에서 시작된 스캔인지
  bool get isProjectScan => projectId != null && stageId != null;

  bool get hasVideo => videoPath != null;
  bool get hasModel => modelPath != null;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'createdAt': createdAt.toIso8601String(),
        'captureMode': captureMode.name,
        'status': status.name,
        'photoCount': photoCount,
        'thumbnailPath': thumbnailPath,
        'videoPath': videoPath,
        'serverId': serverId,
        'modelPath': modelPath,
        'camerasPath': camerasPath,
        'uploadProgress': uploadProgress,
        'processingProgress': processingProgress,
        'processingStage': processingStage,
        'errorMessage': errorMessage,
        'projectId': projectId,
        'stageId': stageId,
        'recordPhase': recordPhase,
        'uploadScanId': uploadScanId,
      };

  factory ScanSession.fromJson(Map<String, dynamic> json) => ScanSession(
        id: json['id'] as String,
        name: json['name'] as String,
        createdAt: DateTime.parse(json['createdAt'] as String),
        captureMode: CaptureMode.values.firstWhere(
          (m) => m.name == json['captureMode'],
          orElse: () => CaptureMode.photo,
        ),
        status: ScanStatus.values.firstWhere(
          (s) => s.name == json['status'],
          orElse: () => ScanStatus.created,
        ),
        photoCount: json['photoCount'] as int? ?? 0,
        thumbnailPath: json['thumbnailPath'] as String?,
        videoPath: json['videoPath'] as String?,
        serverId: json['serverId'] as String?,
        modelPath: json['modelPath'] as String?,
        camerasPath: json['camerasPath'] as String?,
        uploadProgress: (json['uploadProgress'] as num?)?.toDouble() ?? 0.0,
        processingProgress:
            (json['processingProgress'] as num?)?.toDouble() ?? 0.0,
        processingStage: json['processingStage'] as String?,
        errorMessage: json['errorMessage'] as String?,
        projectId: json['projectId'] as String?,
        stageId: json['stageId'] as String?,
        recordPhase: json['recordPhase'] as String?,
        uploadScanId: json['uploadScanId'] as String?,
      );
}
