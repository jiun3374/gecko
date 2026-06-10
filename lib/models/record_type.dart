/// 기록(SiteRecord)의 종류
enum RecordType {
  photo,
  video,
  scan3d;

  String get label {
    switch (this) {
      case RecordType.photo:
        return '사진';
      case RecordType.video:
        return '영상';
      case RecordType.scan3d:
        return '3D 스캔';
    }
  }
}
