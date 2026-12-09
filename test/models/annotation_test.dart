import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/models/annotation.dart';
import 'package:gecko/models/annotation_status.dart';
import 'package:gecko/models/user_role.dart';

void main() {
  test('status label/parse', () {
    expect(AnnotationStatus.unresolved.label, '미해결');
    expect(annotationStatusFromName('resolved'), AnnotationStatus.resolved);
    expect(annotationStatusFromName(null), AnnotationStatus.unresolved);
  });

  test('annotation round-trip + copyWith', () {
    final a = Annotation(
      id: 'a1',
      projectId: 'p1',
      title: '균열',
      body: '벽 균열',
      locationTag: '1F',
      status: AnnotationStatus.unresolved,
      authorName: '홍길동',
      authorRole: UserRole.client,
      createdAt: DateTime(2025, 6, 10),
    );
    final back = Annotation.fromJson(a.toJson());
    expect(back.title, '균열');
    expect(back.authorRole, UserRole.client);
    final replied = a.copyWith(
      reply: '확인했습니다',
      status: AnnotationStatus.resolved,
    );
    expect(replied.reply, '확인했습니다');
    expect(replied.status, AnnotationStatus.resolved);
    expect(replied.title, '균열');
  });
}
