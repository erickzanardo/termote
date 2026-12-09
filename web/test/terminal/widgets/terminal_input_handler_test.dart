import 'package:flutter_test/flutter_test.dart';
import 'package:termote/terminal/terminal.dart';
import 'package:xterm/xterm.dart';

void main() {
  final terminal = Terminal();

  TerminalKeyboardEvent event(
    TerminalKey key, {
    bool ctrl = false,
    bool alt = false,
    bool shift = false,
    TerminalTargetPlatform platform = TerminalTargetPlatform.linux,
  }) => TerminalKeyboardEvent(
    key: key,
    shift: shift,
    ctrl: ctrl,
    alt: alt,
    state: terminal,
    altBuffer: false,
    platform: platform,
  );

  group('termoteInputHandler', () {
    final handler = termoteInputHandler();

    test('sends Ctrl+punctuation control codes', () {
      expect(handler(event(TerminalKey.bracketLeft, ctrl: true)), '\x1b');
      expect(handler(event(TerminalKey.backslash, ctrl: true)), '\x1c');
      expect(handler(event(TerminalKey.bracketRight, ctrl: true)), '\x1d');
      expect(handler(event(TerminalKey.digit6, ctrl: true)), '\x1e');
      expect(handler(event(TerminalKey.minus, ctrl: true)), '\x1f');
      expect(handler(event(TerminalKey.slash, ctrl: true)), '\x1f');
    });

    test('sends Alt+key as ESC + the plain key', () {
      expect(handler(event(TerminalKey.keyB, alt: true)), '\x1bb');
      expect(handler(event(TerminalKey.keyF, alt: true)), '\x1bf');
      expect(handler(event(TerminalKey.period, alt: true)), '\x1b.');
      expect(handler(event(TerminalKey.digit1, alt: true)), '\x1b1');
      expect(handler(event(TerminalKey.backslash, alt: true)), '\x1b\\');
    });

    test('keeps Shift on Alt+letter', () {
      expect(handler(event(TerminalKey.keyB, alt: true, shift: true)), '\x1bB');
    });

    test('falls back to the default handler', () {
      expect(handler(event(TerminalKey.keyC, ctrl: true)), '\x03');
      expect(handler(event(TerminalKey.enter)), '\r');
      expect(
        handler(event(TerminalKey.period, alt: true, shift: true)),
        isNull,
      );
    });

    group('on macOS', () {
      const macos = TerminalTargetPlatform.macos;

      test('leaves Option to compose characters by default', () {
        expect(
          handler(event(TerminalKey.keyE, alt: true, platform: macos)),
          isNull,
        );
        expect(
          handler(event(TerminalKey.digit2, alt: true, platform: macos)),
          isNull,
        );
      });

      test('sends Option+key as ESC + the plain key as Meta', () {
        final meta = termoteInputHandler(optionAsMeta: true);
        expect(
          meta(event(TerminalKey.keyB, alt: true, platform: macos)),
          '\x1bb',
        );
        expect(
          meta(event(TerminalKey.keyF, alt: true, platform: macos)),
          '\x1bf',
        );
        expect(
          meta(event(TerminalKey.digit2, alt: true, platform: macos)),
          '\x1b2',
        );
        expect(
          meta(event(TerminalKey.period, alt: true, platform: macos)),
          '\x1b.',
        );
      });

      test('still sends Ctrl+punctuation', () {
        expect(
          handler(event(TerminalKey.bracketLeft, ctrl: true, platform: macos)),
          '\x1b',
        );
      });
    });
  });

  group('ControlPunctuationInputHandler', () {
    const handler = ControlPunctuationInputHandler();

    test('ignores keys without Ctrl, or with Alt', () {
      expect(handler(event(TerminalKey.bracketLeft)), isNull);
      expect(
        handler(event(TerminalKey.bracketLeft, ctrl: true, alt: true)),
        isNull,
      );
    });
  });

  group('MetaInputHandler', () {
    const handler = MetaInputHandler();

    test('ignores keys without Alt, or with Ctrl', () {
      expect(handler(event(TerminalKey.keyB)), isNull);
      expect(handler(event(TerminalKey.keyB, alt: true, ctrl: true)), isNull);
    });

    test('ignores keys it has no mapping for', () {
      expect(handler(event(TerminalKey.enter, alt: true)), isNull);
    });
  });
}
