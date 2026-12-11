import 'package:flutter_test/flutter_test.dart';
import 'package:termote/terminal/terminal.dart';

void main() {
  group('BeforeUnloadPrompt', () {
    test('does nothing outside the browser', () {
      expect(
        () => BeforeUnloadPrompt()
          ..enable()
          ..enable()
          ..disable()
          ..disable(),
        returnsNormally,
      );
    });
  });
}
