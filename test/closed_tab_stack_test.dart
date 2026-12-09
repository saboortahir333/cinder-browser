import 'package:flutter_test/flutter_test.dart';

import 'package:saboor_browser/browser/session_model.dart';

void main() {
  group('ClosedTabStack.take', () {
    test('removes only that entry and reports it', () {
      final stack = ClosedTabStack();
      final a = TabSnapshot(url: 'https://a.example', title: 'A');
      final b = TabSnapshot(url: 'https://b.example', title: 'B');
      final c = TabSnapshot(url: 'https://c.example', title: 'C');
      stack
        ..push(a)
        ..push(b)
        ..push(c);
      expect(stack.take(b), isTrue);
      expect(stack.length, 2);
      expect(stack.items, [c, a], reason: 'most recent first, b gone');
    });

    test('an unknown snapshot returns false and changes nothing', () {
      final stack = ClosedTabStack();
      final a = TabSnapshot(url: 'https://a.example', title: 'A');
      stack.push(a);
      // Same address but a different snapshot object: not the entry.
      expect(
        stack.take(TabSnapshot(url: 'https://a.example', title: 'A')),
        isFalse,
      );
      expect(stack.length, 1);
    });
  });
}
