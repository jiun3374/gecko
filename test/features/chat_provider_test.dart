import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gecko/features/chat/chat_provider.dart';
import 'package:gecko/models/chat_message.dart';
import 'package:gecko/models/user_role.dart';

ChatMessage _m(String id, String pid, {String? att}) => ChatMessage(
    id: id,
    projectId: pid,
    senderName: 'x',
    senderRole: UserRole.contractor,
    text: 't',
    sentAt: DateTime(2025, 1, int.parse(id.substring(1))),
    attachmentName: att);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('send/forProject/last/attachments persist', () async {
    final p = ChatProvider();
    await p.loadAll();
    await p.send(_m('m1', 'p1'));
    await p.send(_m('m2', 'p1', att: 'a.pdf'));
    await p.send(_m('m3', 'p2'));
    expect(p.forProject('p1').length, 2);
    expect(p.lastFor('p1')!.id, 'm2');
    expect(p.attachments().length, 1);

    final p2 = ChatProvider();
    await p2.loadAll();
    expect(p2.forProject('p1').length, 2);
  });
}
