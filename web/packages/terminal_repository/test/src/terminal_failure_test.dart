import 'package:terminal_repository/terminal_repository.dart';
import 'package:test/test.dart';

void main() {
  group(TerminalConnectionFailure, () {
    test('exposes the error and a readable toString', () {
      const failure = TerminalConnectionFailure('boom');
      expect(failure.error, 'boom');
      expect(failure.toString(), 'TerminalConnectionFailure(boom)');
    });
  });
}
