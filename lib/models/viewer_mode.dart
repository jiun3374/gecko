enum ViewerMode {
  orbit,
  pan,
  path;

  String get label {
    switch (this) {
      case ViewerMode.orbit:
        return '오빗';
      case ViewerMode.pan:
        return '이동';
      case ViewerMode.path:
        return '경로';
    }
  }
}
