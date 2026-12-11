import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:termote/terminal/terminal.dart';

void main() {
  group('tileShortcuts', () {
    const actions = [
      TileAxis.row,
      TileAxis.column,
      TileDirection.left,
      TileDirection.down,
      TileDirection.up,
      TileDirection.right,
    ];
    Object actionOf(TileIntent intent) => switch (intent) {
      SplitTileIntent(:final axis) => axis,
      FocusTileIntent(:final direction) => direction,
    };
    final keys = [
      LogicalKeyboardKey.keyV,
      LogicalKeyboardKey.keyS,
      LogicalKeyboardKey.keyH,
      LogicalKeyboardKey.keyJ,
      LogicalKeyboardKey.keyK,
      LogicalKeyboardKey.keyL,
    ];

    for (final platform in [TargetPlatform.macOS, TargetPlatform.iOS]) {
      test('uses Cmd+Shift on ${platform.name}', () {
        final shortcuts = tileShortcuts(platform);

        expect(shortcuts.keys.map((a) => a.trigger), equals(keys));
        expect(shortcuts.values.map(actionOf), equals(actions));
        for (final activator in shortcuts.keys) {
          expect(
            (activator.meta, activator.alt, activator.control, activator.shift),
            (true, false, false, true),
          );
        }
      });
    }

    for (final platform in [TargetPlatform.linux, TargetPlatform.windows]) {
      test('uses Alt+Shift on ${platform.name}', () {
        final shortcuts = tileShortcuts(platform);

        expect(shortcuts.keys.map((a) => a.trigger), equals(keys));
        for (final activator in shortcuts.keys) {
          expect(
            (activator.meta, activator.alt, activator.control, activator.shift),
            (false, true, false, true),
          );
        }
      });
    }

    test('matches letters whatever their case', () {
      final activator = tileShortcuts(TargetPlatform.linux).keys.first;
      final keyboard = _FakeKeyboard({
        LogicalKeyboardKey.altLeft,
        LogicalKeyboardKey.shiftLeft,
      });

      // With Shift held, the character is uppercase but the key is the same.
      expect(
        activator.accepts(
          const KeyDownEvent(
            physicalKey: PhysicalKeyboardKey.keyV,
            logicalKey: LogicalKeyboardKey.keyV,
            character: 'V',
            timeStamp: Duration.zero,
          ),
          keyboard,
        ),
        isTrue,
      );
    });
  });

  group('describeShortcut', () {
    test('lists the modifiers and the key', () {
      expect(
        describeShortcut(
          const SingleActivator(
            LogicalKeyboardKey.keyV,
            meta: true,
            shift: true,
          ),
        ),
        'Cmd+Shift+V',
      );
      expect(
        describeShortcut(
          const SingleActivator(
            LogicalKeyboardKey.keyH,
            control: true,
            alt: true,
          ),
        ),
        'Ctrl+Alt+H',
      );
    });
  });
}

class _FakeKeyboard extends Fake implements HardwareKeyboard {
  new(this.logicalKeysPressed);

  @override
  final Set<LogicalKeyboardKey> logicalKeysPressed;

  @override
  bool get isAltPressed =>
      logicalKeysPressed.contains(LogicalKeyboardKey.altLeft);

  @override
  bool get isShiftPressed =>
      logicalKeysPressed.contains(LogicalKeyboardKey.shiftLeft);

  @override
  bool get isControlPressed => false;

  @override
  bool get isMetaPressed => false;
}
