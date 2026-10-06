/// 현장(Project) 진행 상태
enum ProjectStatus {
  inProgress,
  completed,
  onHold;

  String get label {
    switch (this) {
      case ProjectStatus.inProgress:
        return '진행중';
      case ProjectStatus.completed:
        return '완료';
      case ProjectStatus.onHold:
        return '보류';
    }
  }
}
