import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:termote/terminal/terminal.dart';
import 'package:xterm/xterm.dart' as xterm;

void main() {
  group('TerminalScreen', () {
    late StreamController<String> output;
    late List<String> inputs;
    late List<(int, int)> sizes;

    setUp(() {
      output = StreamController<String>();
      inputs = [];
      sizes = [];
    });

    tearDown(() => output.close());

    Widget buildSubject({
      Stream<String>? stream,
      OptionKeyMode optionKeyMode = OptionKeyMode.compose,
    }) {
      return MaterialApp(
        home: Scaffold(
          body: TerminalScreen(
            output: stream ?? output.stream,
            onInput: inputs.add,
            onResize: (cols, rows) => sizes.add((cols, rows)),
            optionKeyMode: optionKeyMode,
            autofocus: true,
          ),
        ),
      );
    }

    xterm.Terminal terminalOf(WidgetTester tester) => tester
        .widget<xterm.TerminalView>(find.byType(xterm.TerminalView))
        .terminal;

    String screenOf(WidgetTester tester) =>
        terminalOf(tester).buffer.lines.toList().join('\n');

    testWidgets('renders the output', (tester) async {
      await tester.pumpWidget(buildSubject());

      output.add('hello \x1b[1mworld\x1b[0m');
      await tester.pump();

      expect(screenOf(tester), contains('hello world'));
    });

    testWidgets('reports the size that fits', (tester) async {
      await tester.pumpWidget(buildSubject());

      expect(sizes, isNotEmpty);
      final (cols, rows) = sizes.last;
      expect(cols, greaterThan(0));
      expect(rows, greaterThan(0));
    });

    testWidgets('sends the keys typed', (tester) async {
      await tester.pumpWidget(buildSubject());

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.bracketLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);

      expect(inputs, equals(['\r', '\x1b']));
    });

    testWidgets('follows a new output stream', (tester) async {
      await tester.pumpWidget(buildSubject());
      final other = StreamController<String>();
      addTearDown(other.close);

      await tester.pumpWidget(buildSubject(stream: other.stream));
      other.add('from the new stream');
      await tester.pump();

      expect(screenOf(tester), contains('from the new stream'));
    });

    testWidgets('resets the terminal modes for a new stream', (tester) async {
      await tester.pumpWidget(buildSubject());
      output.add(
        'before\r\nprompt\$ '
        '\x1b[?1049h\x1b[?1h\x1b[?66h\x1b[?1002h\x1b[?1006h\x1b[?1004h'
        '\x1b[?2004h\x1b[?25l\x1b[2;5r',
      );
      await tester.pump();
      final terminal = terminalOf(tester);
      expect(terminal.isUsingAltBuffer, isTrue);
      expect(terminal.cursorKeysMode, isTrue);
      expect(terminal.bracketedPasteMode, isTrue);
      final other = StreamController<String>();
      addTearDown(other.close);

      await tester.pumpWidget(buildSubject(stream: other.stream));

      expect(terminal.isUsingAltBuffer, isFalse);
      expect(terminal.cursorKeysMode, isFalse);
      expect(terminal.appKeypadMode, isFalse);
      expect(terminal.mouseMode, xterm.MouseMode.none);
      expect(terminal.mouseReportMode, xterm.MouseReportMode.normal);
      expect(terminal.reportFocusMode, isFalse);
      expect(terminal.bracketedPasteMode, isFalse);
      expect(terminal.cursorVisibleMode, isTrue);
      expect(terminal.buffer.marginTop, 0);
      expect(terminal.buffer.marginBottom, terminal.viewHeight - 1);
      // The old screen is kept, and the new shell starts on a fresh line.
      expect(screenOf(tester), contains('before'));
      expect(terminal.buffer.cursorX, 0);
    });

    testWidgets('switches Option to Meta on macOS', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      await tester.pumpWidget(buildSubject());

      terminalOf(tester).keyInput(xterm.TerminalKey.keyB, alt: true);
      expect(inputs, isEmpty);

      await tester.pumpWidget(
        buildSubject(optionKeyMode: OptionKeyMode.bothMeta),
      );
      terminalOf(tester).keyInput(xterm.TerminalKey.keyB, alt: true);
      expect(inputs, equals(['\x1bb']));

      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('tells left Option from right Option on macOS', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      await tester.pumpWidget(
        buildSubject(optionKeyMode: OptionKeyMode.leftMeta),
      );

      await tester.sendKeyDownEvent(LogicalKeyboardKey.altRight);
      terminalOf(tester).keyInput(xterm.TerminalKey.keyB, alt: true);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altRight);
      expect(inputs, isEmpty);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      terminalOf(tester).keyInput(xterm.TerminalKey.keyB, alt: true);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      expect(inputs, equals(['\x1bb']));

      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('terminalShortcuts', () {
    SingleActivator activatorFor(
      Map<ShortcutActivator, Intent> shortcuts,
      Type intent,
    ) =>
        shortcuts.entries
                .firstWhere((entry) => entry.value.runtimeType == intent)
                .key
            as SingleActivator;

    test('uses Cmd+C/V on macOS', () {
      final shortcuts = terminalShortcuts(TargetPlatform.macOS);
      final copy = activatorFor(shortcuts, CopySelectionTextIntent);
      final paste = activatorFor(shortcuts, PasteTextIntent);
      expect(copy.trigger, LogicalKeyboardKey.keyC);
      expect((copy.meta, copy.control, copy.shift), (true, false, false));
      expect(paste.trigger, LogicalKeyboardKey.keyV);
      expect((paste.meta, paste.control, paste.shift), (true, false, false));
    });

    test('uses Ctrl+Shift+C/V elsewhere, leaving Ctrl+V and Ctrl+A', () {
      final shortcuts = terminalShortcuts(TargetPlatform.linux);
      final copy = activatorFor(shortcuts, CopySelectionTextIntent);
      final paste = activatorFor(shortcuts, PasteTextIntent);
      expect((copy.meta, copy.control, copy.shift), (false, true, true));
      expect((paste.meta, paste.control, paste.shift), (false, true, true));
      expect(shortcuts, hasLength(2));
    });
  });

  testWidgets('handles its shortcuts before the shell sees the key', (
    tester,
  ) async {
    final inputs = <String>[];
    var invoked = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Actions(
            actions: {
              ActivateIntent: CallbackAction<ActivateIntent>(
                onInvoke: (_) => invoked++,
              ),
            },
            child: TerminalScreen(
              output: const Stream.empty(),
              onInput: inputs.add,
              onResize: (_, _) {},
              shortcuts: const {
                SingleActivator(LogicalKeyboardKey.keyX, alt: true):
                    ActivateIntent(),
              },
              autofocus: true,
            ),
          ),
        ),
      ),
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);

    expect(invoked, 1);
    expect(inputs, isEmpty);
  });

  testWidgets('terminalCellSize measures a character cell', (tester) async {
    final size = terminalCellSize(TextScaler.noScaling);
    final scaled = terminalCellSize(const TextScaler.linear(2));

    expect(size.width, greaterThan(0));
    expect(size.height, greaterThan(0));
    expect(scaled.width, closeTo(size.width * 2, 0.01));
  });

  test('terminalPlatform maps every platform', () {
    expect(
      {for (final p in TargetPlatform.values) p: terminalPlatform(p)},
      equals({
        TargetPlatform.android: xterm.TerminalTargetPlatform.android,
        TargetPlatform.fuchsia: xterm.TerminalTargetPlatform.fuchsia,
        TargetPlatform.iOS: xterm.TerminalTargetPlatform.ios,
        TargetPlatform.linux: xterm.TerminalTargetPlatform.linux,
        TargetPlatform.macOS: xterm.TerminalTargetPlatform.macos,
        TargetPlatform.windows: xterm.TerminalTargetPlatform.windows,
      }),
    );
  });
}
