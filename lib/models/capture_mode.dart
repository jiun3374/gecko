enum CaptureMode {
  photo,
  video;

  String get label {
    switch (this) {
      case CaptureMode.photo:
        return '사진';
      case CaptureMode.video:
        return '동영상';
    }
  }
}
