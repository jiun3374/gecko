class Video {
  final String id;
  final String scanId;
  final String? thumbnailPath;
  final String filePath;
  final DateTime capturedAt;
  final int durationMs;

  Video({
    required this.id,
    required this.scanId,
    this.thumbnailPath,
    required this.filePath,
    required this.capturedAt,
    this.durationMs = 0,
  });

  String get formattedDuration {
    final seconds = durationMs ~/ 1000;
    final min = seconds ~/ 60;
    final sec = seconds % 60;
    return '${min.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}';
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'scanId': scanId,
    'filePath': filePath,
    'thumbnailPath': thumbnailPath,
    'capturedAt': capturedAt.toIso8601String(),
    'durationMs': durationMs,
  };

  factory Video.fromJson(Map<String, dynamic> json) => Video(
    id: json['id'] as String,
    scanId: json['scanId'] as String,
    filePath: json['filePath'] as String,
    thumbnailPath: json['thumbnailPath'] as String?,
    capturedAt: DateTime.parse(json['capturedAt'] as String),
    durationMs: json['durationMs'] as int? ?? 0,
  );
}
