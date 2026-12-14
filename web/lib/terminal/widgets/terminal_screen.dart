import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:termote/terminal/models/option_key_mode.dart';
import 'package:termote/terminal/widgets/terminal_input_handler.dart';
import 'package:xterm/xterm.dart' as xterm;

/// Font family of the terminal, bundled with the app.
const terminalFontFamily = 'JetBrainsMono';

/// Renders a terminal emulator and translates the keyboard into shell input.
///
/// This is the only widget that knows about xterm.dart: the package is barely
/// maintained, so the rest of the app talks to this API and the emulator can
/// be swapped (e.g. for xterm.js) without touching it.
class TerminalScreen extends StatefulWidget {
  const new({
    required this.output,
    required this.onInput,
    required this.onResize,
    this.optionKeyMode = OptionKeyMode.compose,
    this.shortcuts = const {},
    this.focusNode,
    this.autofocus = false,
    super.key,
  });

  /// Text written by the shell, escape sequences included.
  final Stream<String> output;

  /// Called with what the user types or pastes, already encoded for the
  /// shell.
  final ValueChanged<String> onInput;

  /// Called when the number of `cols` and `rows` that fit the widget changes.
  final void Function(int cols, int rows) onResize;

  /// What the Option keys do on macOS; see [termoteInputHandler].
  final OptionKeyMode optionKeyMode;

  /// Shortcuts handled before the key reaches the shell, on top of copy and
  /// paste (see [terminalShortcuts]). Their intents are looked up in the
  /// enclosing [Actions].
  final Map<ShortcutActivator, Intent> shortcuts;

  final FocusNode? focusNode;

  final bool autofocus;

  @override
  State<TerminalScreen> createState() => _TerminalScreenState();
}

class _TerminalScreenState extends State<TerminalScreen> {
  late final xterm.Terminal _terminal = xterm.Terminal(
    maxLines: 10000,
    platform: terminalPlatform(defaultTargetPlatform),
    inputHandler: termoteInputHandler(optionKeyMode: widget.optionKeyMode),
    onOutput: (data) => widget.onInput(data),
    onResize: (cols, rows, _, _) => widget.onResize(cols, rows),
  );
  late StreamSubscription<String> _subscription;

  @override
  void initState() {
    super.initState();
    _subscription = widget.output.listen(_terminal.write);
  }

  @override
  void didUpdateWidget(TerminalScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.output != oldWidget.output) {
      unawaited(_subscription.cancel());
      _resetModes();
      _subscription = widget.output.listen(_terminal.write);
    }
    if (widget.optionKeyMode != oldWidget.optionKeyMode) {
      _terminal.inputHandler = termoteInputHandler(
        optionKeyMode: widget.optionKeyMode,
      );
    }
  }

  /// Turns off what the previous shell switched on, such as the alternate
  /// screen of `vim` or the mouse reporting of `htop`, so a new shell starts
  /// from a sane terminal. The screen and scrollback are kept.
  void _resetModes() {
    _terminal.write(_resetModesSequence);
    if (_terminal.buffer.cursorX != 0) _terminal.write('\r\n');
  }

  @override
  void dispose() {
    unawaited(_subscription.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return xterm.TerminalView(
      _terminal,
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      textStyle: _textStyle,
      shortcuts: {
        ...terminalShortcuts(defaultTargetPlatform),
        ...widget.shortcuts,
      },
    );
  }
}

const _textStyle = xterm.TerminalStyle(fontFamily: terminalFontFamily);

/// The size of a character cell of the terminal, measured like xterm.dart
/// does.
Size terminalCellSize(TextScaler textScaler) {
  const sample = 'mmmmmmmmmm';
  final painter = TextPainter(
    text: TextSpan(text: sample, style: _textStyle.toTextStyle()),
    textDirection: TextDirection.ltr,
    textScaler: textScaler,
  )..layout();
  final size = Size(painter.width / sample.length, painter.height);
  painter.dispose();
  return size;
}

/// DECRST/DECSET sequences restoring the default terminal modes.
const _resetModesSequence =
    '\x1b[?1049l' // main screen buffer
    '\x1b[r' // no scroll region
    '\x1b[0m' // default text attributes
    '\x1b[?1l' // normal cursor keys
    '\x1b[?66l' // normal keypad
    '\x1b[?6l' // absolute cursor origin
    '\x1b[?7h' // auto-wrap
    '\x1b[?25h' // visible cursor
    '\x1b[?1000l' // no mouse reporting
    '\x1b[?1006l' // normal mouse report encoding
    '\x1b[?1004l' // no focus reporting
    '\x1b[?2004l'; // no bracketed paste

/// Copy and paste shortcuts of the terminal on [platform].
///
/// They replace xterm.dart's defaults, which bind Ctrl+V (paste) and Ctrl+A
/// (select all) on Linux and Windows, keys the shell needs. Copy and paste
/// use Cmd+C/V on Apple platforms and Ctrl+Shift+C/V elsewhere.
@visibleForTesting
Map<ShortcutActivator, Intent> terminalShortcuts(TargetPlatform platform) {
  final apple =
      platform == TargetPlatform.macOS || platform == TargetPlatform.iOS;
  return {
    SingleActivator(
      LogicalKeyboardKey.keyC,
      control: !apple,
      meta: apple,
      shift: !apple,
    ): CopySelectionTextIntent.copy,
    SingleActivator(
      LogicalKeyboardKey.keyV,
      control: !apple,
      meta: apple,
      shift: !apple,
    ): const PasteTextIntent(
      SelectionChangedCause.keyboard,
    ),
  };
}

/// The xterm.dart counterpart of [platform].
@visibleForTesting
xterm.TerminalTargetPlatform terminalPlatform(TargetPlatform platform) =>
    switch (platform) {
      TargetPlatform.android => xterm.TerminalTargetPlatform.android,
      TargetPlatform.fuchsia => xterm.TerminalTargetPlatform.fuchsia,
      TargetPlatform.iOS => xterm.TerminalTargetPlatform.ios,
      TargetPlatform.linux => xterm.TerminalTargetPlatform.linux,
      TargetPlatform.macOS => xterm.TerminalTargetPlatform.macos,
      TargetPlatform.windows => xterm.TerminalTargetPlatform.windows,
    };
