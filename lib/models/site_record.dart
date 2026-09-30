import 'record_phase.dart';
import 'record_type.dart';
import 'scan_session.dart';
import 'scan_status.dart';

/// 한 시점의 시공 기록 한 건. 공정(Stage) 아래에 쌓인다.
///
/// - photo/video: [filePath]에 사진·영상 파일 경로.
/// - scan3d: 기존 3D 파이프라인(업로드→서버→PLY) 필드를 흡수해서 담는다.
///   ([serverId], [modelPath], [camerasPath], [scanStatus], 진행률 등)
class SiteRecord {
  final String id;
  final RecordType type;

  /// 전/중/후 비교·증빙 태그
  RecordPhase phase;

  final DateTime capturedAt;

  /// 캡션/메모 (예: "거실 동쪽 벽")
  String? caption;

  /// 사진·영상 파일 경로 (photo/video일 때)
  String? filePath;

  /// 목록 썸네일
  String? thumbnailPath;

  // ── 3D 스캔(scan3d)용 파이프라인 필드 ──
  ScanStatus? scanStatus;
  String? serverId;
  String? modelPath;
  String? camerasPath;
  // ── 클라우드 공유용 (Firebase Storage 다운로드 URL) ──
  // modelPath/camerasPath는 스캔한 기기의 로컬 경로라 상대는 못 본다.
  // 이 URL이 있으면 상대 기기가 다운로드해서 볼 수 있다.
  String? modelUrl;
  String? camerasUrl;
  double uploadProgress;
  double processingProgress;
  String? processingStage;
  String? errorMessage;

  SiteRecord({
    required this.id,
    required this.type,
    this.phase = RecordPhase.during,
    required this.capturedAt,
    this.caption,
    this.filePath,
    this.thumbnailPath,
    this.scanStatus,
    this.serverId,
    this.modelPath,
    this.camerasPath,
    this.modelUrl,
    this.camerasUrl,
    this.uploadProgress = 0.0,
    this.processingProgress = 0.0,
    this.processingStage,
    this.errorMessage,
  });

  bool get isScan => type == RecordType.scan3d;
  bool get hasModel => modelPath != null;

  /// 로컬 파일이든 클라우드 URL이든, 볼 수 있는 모델이 있는지.
  bool get hasViewableModel => modelPath != null || modelUrl != null;

  /// 기존 3D 파이프라인의 [ScanSession]을 3D 스캔 기록으로 변환.
  /// 파이프라인을 건드리지 않고, 완료된(또는 진행 중) 스캔을 현장 기록으로
  /// 끌어오기 위한 다리. 파일 경로는 절대경로라 그대로 유효하다.
  factory SiteRecord.fromScanSession(
    ScanSession session, {
    String? id,
    RecordPhase phase = RecordPhase.during,
    String? caption,
  }) =>
      SiteRecord(
        id: id ?? session.id,
        type: RecordType.scan3d,
        phase: phase,
        capturedAt: session.createdAt,
        caption: caption ?? session.name,
        filePath: session.videoPath,
        thumbnailPath: session.thumbnailPath,
        scanStatus: session.status,
        serverId: session.serverId,
        modelPath: session.modelPath,
        camerasPath: session.camerasPath,
        uploadProgress: session.uploadProgress,
        processingProgress: session.processingProgress,
        processingStage: session.processingStage,
        errorMessage: session.errorMessage,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.name,
        'phase': phase.name,
        'capturedAt': capturedAt.toIso8601String(),
        'caption': caption,
        'filePath': filePath,
        'thumbnailPath': thumbnailPath,
        'scanStatus': scanStatus?.name,
        'serverId': serverId,
        'modelPath': modelPath,
        'camerasPath': camerasPath,
        'modelUrl': modelUrl,
        'camerasUrl': camerasUrl,
        'uploadProgress': uploadProgress,
        'processingProgress': processingProgress,
        'processingStage': processingStage,
        'errorMessage': errorMessage,
      };

  factory SiteRecord.fromJson(Map<String, dynamic> json) => SiteRecord(
        id: json['id'] as String,
        type: RecordType.values.firstWhere(
          (t) => t.name == json['type'],
          orElse: () => RecordType.photo,
        ),
        phase: RecordPhase.values.firstWhere(
          (p) => p.name == json['phase'],
          orElse: () => RecordPhase.during,
        ),
        capturedAt: DateTime.parse(json['capturedAt'] as String),
        caption: json['caption'] as String?,
        filePath: json['filePath'] as String?,
        thumbnailPath: json['thumbnailPath'] as String?,
        scanStatus: json['scanStatus'] == null
            ? null
            : ScanStatus.values.firstWhere(
                (s) => s.name == json['scanStatus'],
                orElse: () => ScanStatus.created,
              ),
        serverId: json['serverId'] as String?,
        modelPath: json['modelPath'] as String?,
        camerasPath: json['camerasPath'] as String?,
        modelUrl: json['modelUrl'] as String?,
        camerasUrl: json['camerasUrl'] as String?,
        uploadProgress: (json['uploadProgress'] as num?)?.toDouble() ?? 0.0,
        processingProgress:
            (json['processingProgress'] as num?)?.toDouble() ?? 0.0,
        processingStage: json['processingStage'] as String?,
        errorMessage: json['errorMessage'] as String?,
      );
}
