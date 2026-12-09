import 'package:xterm/xterm.dart';

/// Translates key presses into the bytes sent to the shell.
///
/// Fills gaps in xterm.dart 4.0.0's `defaultInputHandler`, found in the #12
/// spike, and falls back to it for everything else:
/// - Ctrl only maps A-Z, so Ctrl+`[ \ ] ^ _ /` send nothing.
/// - Alt+letter sends `ESC` + an *uppercase* letter and Alt+punctuation sends
///   nothing, while readline's Alt+b, Alt+f and Alt+. need `ESC` + the plain
///   key.
///
/// On macOS, Option composes characters by default (Option+e is a dead
/// acute, Option+2 is `@` on a German layout), as in Terminal.app. With
/// [optionAsMeta] it acts as Meta instead, like Alt everywhere else.
TerminalInputHandler termoteInputHandler({bool optionAsMeta = false}) =>
    CascadeInputHandler([
      const ControlPunctuationInputHandler(),
      MetaInputHandler(optionAsMeta: optionAsMeta),
      defaultInputHandler,
    ]);

const Map<TerminalKey, String> _ctrlPunctuation = {
  TerminalKey.bracketLeft: '\x1b',
  TerminalKey.backslash: '\x1c',
  TerminalKey.bracketRight: '\x1d',
  TerminalKey.digit6: '\x1e', // Ctrl+^
  TerminalKey.minus: '\x1f', // Ctrl+_
  TerminalKey.slash: '\x1f', // Ctrl+/ (readline undo)
};

/// Sends the control codes of Ctrl+`[ \ ] ^ _ /`.
class ControlPunctuationInputHandler implements TerminalInputHandler {
  const new();

  @override
  String? call(TerminalKeyboardEvent event) {
    if (!event.ctrl || event.alt) return null;
    return _ctrlPunctuation[event.key];
  }
}

const Map<TerminalKey, String> _altPunctuation = {
  TerminalKey.period: '.',
  TerminalKey.comma: ',',
  TerminalKey.slash: '/',
  TerminalKey.minus: '-',
  TerminalKey.equal: '=',
  TerminalKey.semicolon: ';',
  TerminalKey.quote: "'",
  TerminalKey.backquote: '`',
  TerminalKey.bracketLeft: '[',
  TerminalKey.bracketRight: ']',
  TerminalKey.backslash: r'\',
};

/// Sends Alt+key as `ESC` + the unmodified key: lowercase letters (uppercase
/// with Shift), digits and punctuation.
///
/// On macOS it does so only with [optionAsMeta]; otherwise Option is left to
/// the platform to compose characters.
class MetaInputHandler implements TerminalInputHandler {
  const new({this.optionAsMeta = false});

  /// Whether Option acts as Meta on macOS.
  final bool optionAsMeta;

  @override
  String? call(TerminalKeyboardEvent event) {
    if (!event.alt || event.ctrl) return null;
    if (event.platform == TerminalTargetPlatform.macos && !optionAsMeta) {
      return null;
    }
    final key = event.key;
    if (key.index >= TerminalKey.keyA.index &&
        key.index <= TerminalKey.keyZ.index) {
      final char = String.fromCharCode(
        key.index - TerminalKey.keyA.index + 0x61,
      );
      return '\x1b${event.shift ? char.toUpperCase() : char}';
    }
    if (event.shift) return null;
    final name = key.name;
    if (name.length == 6 && name.startsWith('digit')) return '\x1b${name[5]}';
    final char = _altPunctuation[key];
    return char == null ? null : '\x1b$char';
  }
}
