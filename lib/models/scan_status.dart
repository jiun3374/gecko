/// 스캔 세션의 상태를 나타내는 enum
enum ScanStatus {
  created,
  capturing,
  readyToUpload,
  uploading,
  processing,
  completed,
  failed;

  String get label {
    switch (this) {
      case ScanStatus.created:
        return '생성됨';
      case ScanStatus.capturing:
        return '촬영중';
      case ScanStatus.readyToUpload:
        return '준비완료';
      case ScanStatus.uploading:
        return '업로드';
      case ScanStatus.processing:
        return '처리중';
      case ScanStatus.completed:
        return '완료';
      case ScanStatus.failed:
        return '실패';
    }
  }
}
