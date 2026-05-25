enum ViewerMode {
  orbit,
  click;

  String get label {
    switch (this) {
      case ViewerMode.orbit:
        return '회전';
      case ViewerMode.click:
        return '클릭이동';
    }
  }
}
