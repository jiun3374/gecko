class ProcessingStatusResponse {
  final String serverId;
  final String status;
  final double progress;
  final String? stage;
  final String? modelUrl;
  final int? estimatedRemainingSeconds;
  final String? errorMessage;

  ProcessingStatusResponse({
    required this.serverId,
    required this.status,
    required this.progress,
    this.stage,
    this.modelUrl,
    this.estimatedRemainingSeconds,
    this.errorMessage,
  });

  bool get isQueued => status == 'queued';
  bool get isProcessing => status == 'processing';
  bool get isCompleted => status == 'completed';
  bool get isFailed => status == 'failed';

  factory ProcessingStatusResponse.fromJson(Map<String, dynamic> json) =>
      ProcessingStatusResponse(
        serverId: json['scan_id'] as String,
        status: json['status'] as String,
        progress: (json['progress'] as num?)?.toDouble() ?? 0.0,
        stage: json['stage'] as String?,
        modelUrl: json['model_url'] as String?,
        estimatedRemainingSeconds:
            json['estimated_remaining_seconds'] as int?,
        errorMessage: json['error_message'] as String?,
      );
}
