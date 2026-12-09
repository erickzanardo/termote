import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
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
    this.optionAsMeta = false,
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

  /// Whether Option acts as Meta on macOS; see [termoteInputHandler].
  final bool optionAsMeta;

  final FocusNode? focusNode;

  final bool autofocus;

  @override
  State<TerminalScreen> createState() => _TerminalScreenState();
}

class _TerminalScreenState extends State<TerminalScreen> {
  late final xterm.Terminal _terminal = xterm.Terminal(
    maxLines: 10000,
    platform: terminalPlatform(defaultTargetPlatform),
    inputHandler: termoteInputHandler(optionAsMeta: widget.optionAsMeta),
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
      _subscription = widget.output.listen(_terminal.write);
    }
    if (widget.optionAsMeta != oldWidget.optionAsMeta) {
      _terminal.inputHandler = termoteInputHandler(
        optionAsMeta: widget.optionAsMeta,
      );
    }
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
      textStyle: const xterm.TerminalStyle(fontFamily: terminalFontFamily),
      shortcuts: terminalShortcuts(defaultTargetPlatform),
    );
  }
}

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
