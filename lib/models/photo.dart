class Photo {
  final String id;
  final String scanId;
  final String filePath;
  final DateTime capturedAt;

  Photo({
    required this.id,
    required this.scanId,
    required this.filePath,
    required this.capturedAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'scanId': scanId,
        'filePath': filePath,
        'capturedAt': capturedAt.toIso8601String(),
      };

  factory Photo.fromJson(Map<String, dynamic> json) => Photo(
        id: json['id'] as String,
        scanId: json['scanId'] as String,
        filePath: json['filePath'] as String,
        capturedAt: DateTime.parse(json['capturedAt'] as String),
      );
}
