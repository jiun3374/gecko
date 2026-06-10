/// 시공 시점 태그 — 전/중/후 비교·증빙의 기준.
/// (공정 단계 Stage와는 별개. 같은 위치의 before↔after를 비교하기 위한 태그)
enum RecordPhase {
  before,
  during,
  after;

  String get label {
    switch (this) {
      case RecordPhase.before:
        return '시공 전';
      case RecordPhase.during:
        return '시공 중';
      case RecordPhase.after:
        return '시공 후';
    }
  }
}
