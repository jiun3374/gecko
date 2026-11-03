import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/models/participant.dart';
import 'package:gecko/models/project.dart';
import 'package:gecko/models/stage.dart';

void main() {
  test('project extended fields round-trip', () {
    final p = Project(
      id: 'p1',
      name: '한강 신축',
      createdAt: DateTime(2025, 1, 1),
      ownerName: '한강개발',
      contractNo: '2024-HG-017',
      contractAmount: '385억 원',
      startDate: DateTime(2024, 3, 15),
      dueDate: DateTime(2025, 9, 30),
      nextMilestone: '외벽 마감 완료',
      participants: [Participant(name: '김민준', role: 'PM')],
      deliverables: ['구조 도면', '설비 계획서'],
    );
    final back = Project.fromJson(p.toJson());
    expect(back.ownerName, '한강개발');
    expect(back.contractNo, '2024-HG-017');
    expect(back.participants.first.name, '김민준');
    expect(back.deliverables, ['구조 도면', '설비 계획서']);
    expect(back.startDate, DateTime(2024, 3, 15));
  });

  test('currentStageLabel = 첫 미완료 공정', () {
    final p = Project(
      id: 'p',
      name: 'n',
      createdAt: DateTime(2025, 1, 1),
      stages: [
        Stage(
          id: 's1',
          name: '철거',
          createdAt: DateTime(2025, 1, 1),
          completedAt: DateTime(2025, 1, 2),
        ),
        Stage(id: 's2', name: '골조', createdAt: DateTime(2025, 1, 1)),
      ],
    );
    expect(p.currentStageLabel, '골조');
  });
}
