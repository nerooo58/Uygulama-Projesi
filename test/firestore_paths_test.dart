import 'package:flutter_test/flutter_test.dart';
import 'package:uygulama_projesi/core/firestore/firestore_paths.dart';

void main() {
  group('FirestorePaths canonical pair paths', () {
    test('friendship and conversation paths are stable regardless of UID order', () {
      expect(
        FirestorePaths.friendship('uid-a', 'uid-b'),
        FirestorePaths.friendship('uid-b', 'uid-a'),
      );
      expect(
        FirestorePaths.directConversation('uid-a', 'uid-b'),
        FirestorePaths.directConversation('uid-b', 'uid-a'),
      );
    });

    test('UID pairs remain unambiguous as separate Firestore path segments', () {
      expect(
        FirestorePaths.friendship('a', 'bc'),
        isNot(FirestorePaths.friendship('ab', 'c')),
      );
      expect(
        FirestorePaths.friendship('a', 'bc'),
        'friendships/a/relationships/bc',
      );
    });

    test('rejects empty and self pairs', () {
      expect(() => FirestorePaths.friendship('', 'uid-b'), throwsArgumentError);
      expect(() => FirestorePaths.directConversation('uid-a', 'uid-a'), throwsArgumentError);
    });
  });
}
