class ProcessingStatusResponse {
  final String serverId;
  final String status;
  final double progress;
  final String? stage;

  /// Gaussian Splatting 번들의 5개 .bytes 파일 URL.
  /// 서버 응답에 모두 있어야 다운로드 가능.
  final String? chunkUrl;
  final String? colorUrl;
  final String? otherUrl;
  final String? posUrl;
  final String? shUrl;

  /// 카메라 메타데이터 JSON URL
  final String? camerasUrl;

  /// 촬영 경로에서 고른 이동 시점(viewpoints.json) URL. 서버가 주면 받아 둔다.
  final String? viewpointsUrl;

  /// (legacy) 단일 PLY/바이너리 URL — gs 번들 도입 전 호환용.
  final String? modelUrl;

  final int? estimatedRemainingSeconds;
  final String? errorMessage;

  /// 서버가 주는 사람용 안내(대기 순번, "처리 PC가 꺼져 있어요" 등). 없으면 null.
  final String? message;

  ProcessingStatusResponse({
    required this.serverId,
    required this.status,
    required this.progress,
    this.stage,
    this.chunkUrl,
    this.colorUrl,
    this.otherUrl,
    this.posUrl,
    this.shUrl,
    this.camerasUrl,
    this.viewpointsUrl,
    this.modelUrl,
    this.estimatedRemainingSeconds,
    this.errorMessage,
    this.message,
  });

  bool get isQueued => status == 'queued';
  bool get isProcessing =>
      status == 'processing' || status == 'running' || status == 'training';
  bool get isCompleted => status == 'completed' || status == 'done';
  bool get isFailed => status == 'failed' || status == 'error';

  /// 5개 .bytes URL이 모두 채워졌는지
  bool get hasGsBundle =>
      chunkUrl != null &&
      colorUrl != null &&
      otherUrl != null &&
      posUrl != null &&
      shUrl != null;

  factory ProcessingStatusResponse.fromJson(Map<String, dynamic> json) =>
      ProcessingStatusResponse(
        serverId:
            (json['job_id'] ?? json['scan_id'] ?? json['id'] ?? '')
                .toString(),
        status: (json['status'] as String?) ?? 'unknown',
        progress: _parseProgress(json),
        stage: json['stage'] as String? ??
            json['current_stage'] as String?,
        chunkUrl: json['chunk_url'] as String?,
        colorUrl: json['color_url'] as String?,
        otherUrl: json['other_url'] as String?,
        posUrl: json['pos_url'] as String?,
        shUrl: json['sh_url'] as String?,
        camerasUrl: json['cameras_url'] as String?,
        viewpointsUrl: json['viewpoints_url'] as String? ??
            (json['mobile_bins_url'] is String
                ? '${json['mobile_bins_url']}/viewpoints.json'
                : null),
        modelUrl: json['model_url'] as String? ??
            json['result_url'] as String?,
        estimatedRemainingSeconds:
            json['estimated_remaining_seconds'] as int? ??
                json['eta'] as int?,
        errorMessage: json['error_message'] as String? ??
            json['error'] as String?,
        message: (json['message'] as String?)?.trim().isEmpty ?? true
            ? null
            : json['message'] as String,
      );

  static double _parseProgress(Map<String, dynamic> json) {
    final val = json['progress'];
    if (val is num) return val.toDouble();
    if (val is String) return double.tryParse(val) ?? 0.0;
    return 0.0;
  }
}
