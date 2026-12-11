import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:termote/terminal/tiling/tiling.dart';

/// What a tiling shortcut does.
sealed class TileIntent extends Intent {
  const new();
}

/// Splits the focused tile along [axis].
final class SplitTileIntent extends TileIntent {
  const new(this.axis);

  final TileAxis axis;
}

/// Moves the focus to the tile next to the focused one in [direction].
final class FocusTileIntent extends TileIntent {
  const new(this.direction);

  final TileDirection direction;
}

/// Tiling shortcuts of the terminal on [platform], in the order they are
/// listed to the user.
///
/// They use Cmd+Shift on Apple platforms and Alt+Shift elsewhere. Letters
/// match whatever their case, which is why a stacked split uses S: with
/// Shift held, H would be the same keypress as focus-left.
Map<SingleActivator, TileIntent> tileShortcuts(TargetPlatform platform) {
  final apple =
      platform == TargetPlatform.macOS || platform == TargetPlatform.iOS;
  SingleActivator activator(LogicalKeyboardKey key) =>
      SingleActivator(key, meta: apple, alt: !apple, shift: true);
  return {
    activator(LogicalKeyboardKey.keyV): const SplitTileIntent(TileAxis.row),
    activator(LogicalKeyboardKey.keyS): const SplitTileIntent(TileAxis.column),
    activator(LogicalKeyboardKey.keyH): const FocusTileIntent(
      TileDirection.left,
    ),
    activator(LogicalKeyboardKey.keyJ): const FocusTileIntent(
      TileDirection.down,
    ),
    activator(LogicalKeyboardKey.keyK): const FocusTileIntent(TileDirection.up),
    activator(LogicalKeyboardKey.keyL): const FocusTileIntent(
      TileDirection.right,
    ),
  };
}

/// How [activator] is written for the user, e.g. `Cmd+Shift+V`.
String describeShortcut(SingleActivator activator) => [
  if (activator.control) 'Ctrl',
  if (activator.meta) 'Cmd',
  if (activator.alt) 'Alt',
  if (activator.shift) 'Shift',
  activator.trigger.keyLabel,
].join('+');
