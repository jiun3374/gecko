enum PhotoShutterMode {
  manual,
  auto;

  String get label {
    switch (this) {
      case PhotoShutterMode.manual:
        return '수동';
      case PhotoShutterMode.auto:
        return '자동';
    }
  }
}
