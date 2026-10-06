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

  /// 학습 중 단계별 미리보기 PLY(서버 preview). 첫 미리보기 전에는 null.
  final TrainingPreview? preview;

  /// 서버가 고른 시작 사진·이동 경로(views.json: {start:{name}, path:[{name}]}) URL.
  final String? viewsUrl;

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
    this.viewsUrl,
    this.preview,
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
        viewsUrl: json['views_url'] as String?,
        preview: json['preview'] is Map
            ? TrainingPreview.fromJson(json['preview'] as Map)
            : null,
        modelUrl: json['model_url'] as String? ??
            json['result_url'] as String?,
        estimatedRemainingSeconds:
            json['estimated_remaining_seconds'] as int? ??
                json['eta'] as int?,
        // 실패 이유: error_message > error > (실패 상태일 때) message — gs_docker는 message에 담아 준다
        errorMessage: json['error_message'] as String? ??
            json['error'] as String? ??
            (json['status'] == 'failed' || json['status'] == 'error'
                ? json['message'] as String?
                : null),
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

/// 서버 학습 중 미리보기(GET /jobs/{id} 의 preview). 학습 2·5·10·20·35·50·75% 지점에 한 번씩.
/// 미리보기 PLY 는 최종 모델과 같은 좌표(SH 제외, 최대 20만 개).
class TrainingPreview {
  final int step;
  final int total;

  /// 몇 번째 미리보기인지(1부터)
  final int index;
  final String url;
  final String? viewsUrl;

  /// 지금까지 나온 단계 수
  final int stepCount;

  const TrainingPreview({
    required this.step,
    required this.total,
    required this.index,
    required this.url,
    this.viewsUrl,
    required this.stepCount,
  });

  /// 학습 진행 비율(0~1)
  double get ratio => total <= 0 ? 0 : (step / total).clamp(0.0, 1.0);

  static TrainingPreview? fromJson(Map<dynamic, dynamic> m) {
    final url = m['url'];
    final step = (m['step'] as num?)?.toInt();
    if (url is! String || step == null) return null;
    return TrainingPreview(
      step: step,
      total: (m['total'] as num?)?.toInt() ?? 0,
      index: (m['index'] as num?)?.toInt() ?? 0,
      url: url,
      viewsUrl: m['views_url'] as String?,
      stepCount: (m['steps'] as List?)?.length ?? 0,
    );
  }
}
