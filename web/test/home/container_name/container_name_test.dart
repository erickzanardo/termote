import 'package:flutter_test/flutter_test.dart';
import 'package:termote/home/home.dart';

void main() {
  group('isValidContainerName', () {
    test('accepts the names the server accepts', () {
      for (final name in ['dev', 'My_box.1-2', 'a' * 63]) {
        expect(isValidContainerName(name), isTrue, reason: name);
      }
    });

    test('rejects other names', () {
      for (final name in ['', 'a', '-dev', 'has space', 'a/b', 'a' * 64]) {
        expect(isValidContainerName(name), isFalse, reason: name);
      }
    });
  });

  group('defaultCloneName', () {
    test('appends -copy', () {
      expect(defaultCloneName('dev', {}), 'dev-copy');
    });

    test('numbers the copy when the name is taken', () {
      expect(defaultCloneName('dev', {'dev-copy', 'dev-copy-2'}), 'dev-copy-3');
    });

    test('shortens a long source to stay valid', () {
      final long = 'a' * 63;
      final name = defaultCloneName(long, {});
      expect(name, '${'a' * 58}-copy');
      expect(isValidContainerName(name), isTrue);
      expect(defaultCloneName(long, {name}), '${'a' * 56}-copy-2');
    });
  });
}
