import 'package:terminal_repository/terminal_repository.dart';
import 'package:test/test.dart';

void main() {
  group(TerminalClosure, () {
    const closure = TerminalClosure(
      reason: TerminalCloseReason.sessionEnded,
      code: 1000,
      message: 'bye',
    );

    test('supports value equality', () {
      expect(
        closure,
        const TerminalClosure(
          reason: TerminalCloseReason.sessionEnded,
          code: 1000,
          message: 'bye',
        ),
      );
      expect(
        closure,
        isNot(const TerminalClosure(reason: TerminalCloseReason.sessionEnded)),
      );
      expect(
        closure.hashCode,
        const TerminalClosure(
          reason: TerminalCloseReason.sessionEnded,
          code: 1000,
          message: 'bye',
        ).hashCode,
      );
    });

    test('has a readable toString', () {
      expect(
        closure.toString(),
        'TerminalClosure(reason: TerminalCloseReason.sessionEnded, '
        'code: 1000, message: bye)',
      );
    });
  });
}
