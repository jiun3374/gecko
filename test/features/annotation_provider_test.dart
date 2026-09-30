import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gecko/features/annotations/annotation_provider.dart';
import 'package:gecko/models/annotation.dart';
import 'package:gecko/models/annotation_status.dart';
import 'package:gecko/models/user_role.dart';

Annotation _mk(String id, String pid) => Annotation(
    id: id,
    projectId: pid,
    title: 't',
    body: 'b',
    authorName: 'x',
    authorRole: UserRole.client,
    createdAt: DateTime(2025, 1, 1));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('add/forProject/reply persists', () async {
    final p = AnnotationProvider();
    await p.loadAll();
    await p.add(_mk('a1', 'p1'));
    await p.add(_mk('a2', 'p2'));
    expect(p.forProject('p1').length, 1);
    await p.reply('a1', '답변', status: AnnotationStatus.resolved);
    expect(p.forProject('p1').first.reply, '답변');
    expect(p.forProject('p1').first.status, AnnotationStatus.resolved);

    final p2 = AnnotationProvider();
    await p2.loadAll();
    expect(p2.forProject('p1').first.reply, '답변');
  });
}
