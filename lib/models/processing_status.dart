class ProcessingStatusResponse {
  final String serverId;
  final String status;
  final double progress;
  final String? stage;
  final String? modelUrl;
  final String? camerasUrl;
  final int? estimatedRemainingSeconds;
  final String? errorMessage;

  ProcessingStatusResponse({
    required this.serverId,
    required this.status,
    required this.progress,
    this.stage,
    this.modelUrl,
    this.camerasUrl,
    this.estimatedRemainingSeconds,
    this.errorMessage,
  });

  bool get isQueued => status == 'queued';
  bool get isProcessing =>
      status == 'processing' || status == 'running' || status == 'training';
  bool get isCompleted => status == 'completed' || status == 'done';
  bool get isFailed => status == 'failed' || status == 'error';

  factory ProcessingStatusResponse.fromJson(Map<String, dynamic> json) =>
      ProcessingStatusResponse(
        serverId:
            (json['job_id'] ?? json['scan_id'] ?? json['id'] ?? '')
                .toString(),
        status: (json['status'] as String?) ?? 'unknown',
        progress: _parseProgress(json),
        stage: json['stage'] as String? ??
            json['current_stage'] as String?,
        modelUrl: json['model_url'] as String? ??
            json['result_url'] as String?,
        camerasUrl: json['cameras_url'] as String?,
        estimatedRemainingSeconds:
            json['estimated_remaining_seconds'] as int? ??
                json['eta'] as int?,
        errorMessage: json['error_message'] as String? ??
            json['error'] as String?,
      );

  static double _parseProgress(Map<String, dynamic> json) {
    final val = json['progress'];
    if (val is num) return val.toDouble();
    if (val is String) return double.tryParse(val) ?? 0.0;
    return 0.0;
  }
}
