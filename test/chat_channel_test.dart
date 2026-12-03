import 'package:flutter_test/flutter_test.dart';
import 'package:upendo_app/models/chat_channel.dart';

void main() {
  group('ChatChannel.canDelete', () {
    test('1:1 chat: only the sender may delete', () {
      final c = ChatChannel.conversation('alice_bob');
      expect(c.canDelete(senderId: 'alice', myUid: 'alice'), isTrue);
      expect(c.canDelete(senderId: 'alice', myUid: 'bob'), isFalse);
      expect(c.canDelete(senderId: 'alice', myUid: null), isFalse);
    });

    test('group chat: sender or the group owner', () {
      final c = ChatChannel.group('g1', ownerId: 'owner');
      expect(c.canDelete(senderId: 'bob', myUid: 'bob'), isTrue);
      expect(c.canDelete(senderId: 'bob', myUid: 'owner'), isTrue);
      expect(c.canDelete(senderId: 'bob', myUid: 'carol'), isFalse);
    });

    test('subcategory chat: sender only', () {
      final c = ChatChannel.subcategory('c1');
      expect(c.canDelete(senderId: 'bob', myUid: 'bob'), isTrue);
      expect(c.canDelete(senderId: 'bob', myUid: 'carol'), isFalse);
    });
  });
}
