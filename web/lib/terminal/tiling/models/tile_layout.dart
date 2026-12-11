import 'dart:math' as math;

import 'package:equatable/equatable.dart';
import 'package:termote/terminal/tiling/models/tile_rect.dart';

/// How a [TileSplit] lays out its children.
enum TileAxis {
  /// Children side by side, left to right, with vertical dividers between
  /// them.
  row,

  /// Children stacked, top to bottom, with horizontal dividers between them.
  column,
}

/// A direction to move the focus in, see [TileLayout.tileInDirection].
enum TileDirection { left, down, up, right }

/// How close two edges have to be to touch. Thirds don't add up exactly.
const _epsilon = 1e-9;

/// An immutable tree of tiles: either a single [TileLeaf] or a [TileSplit].
///
/// The operations here keep two invariants, so that siblings always share
/// their space equally and adding a same-axis sibling gives equal shares:
/// - a split has at least two children;
/// - a split has no child split on the same axis.
sealed class TileLayout extends Equatable {
  const new();

  /// Whether the tile [id] is in this layout.
  bool contains(int id);

  /// The id of the first tile, in reading order.
  int get firstLeafId;

  /// The id of the last tile, in reading order.
  int get lastLeafId;

  /// Splits the tile [id] along [axis], adding the tile [newId] after it,
  /// to its right for [TileAxis.row] or below it for [TileAxis.column].
  ///
  /// When the split holding [id] already has that [axis], the new tile joins
  /// it as a sibling, so all siblings share the space equally. Otherwise the
  /// tile is replaced by a new split of the two tiles.
  ///
  /// Returns this layout unchanged when it has no tile [id].
  TileLayout split(int id, TileAxis axis, {required int newId});

  /// Removes the tile [id], or returns `null` when it was the only tile.
  ///
  /// A split left with one child collapses into that child, and a child
  /// split that ends up on its parent's axis is merged into the parent.
  ///
  /// Returns this layout unchanged when it has no tile [id].
  TileLayout? remove(int id);

  /// The tile that takes the focus when the tile [id] is removed.
  ///
  /// This is the last tile of its previous sibling or, when it is the first
  /// child, the first tile of its next sibling. Returns `null` when [id] is
  /// the only tile, or not in this layout.
  int? neighbourOf(int id);

  /// Each tile's rectangle, as fractions of the whole area, in reading
  /// order.
  Map<int, TileRect> rects() => Map.fromEntries(_rects(TileRect.full));

  Iterable<MapEntry<int, TileRect>> _rects(TileRect bounds);

  /// The tile next to the tile [id] in [direction], or `null` when there is
  /// none, such as at the edge of the layout. There is no wrap-around.
  ///
  /// It is the tile whose edge touches the tile [id]'s edge on that side and
  /// that overlaps it the most along the other axis. Ties go to the first
  /// tile in reading order: the topmost one when moving left or right, the
  /// leftmost one when moving up or down.
  int? tileInDirection(int id, TileDirection direction) {
    final rects = this.rects();
    final from = rects[id];
    if (from == null) return null;

    int? best;
    var bestOverlap = _epsilon;
    for (final MapEntry(key: candidate, value: rect) in rects.entries) {
      final (touches, overlap) = switch (direction) {
        TileDirection.left => (
          _near(rect.right, from.left),
          _overlap(rect.top, rect.bottom, from.top, from.bottom),
        ),
        TileDirection.right => (
          _near(rect.left, from.right),
          _overlap(rect.top, rect.bottom, from.top, from.bottom),
        ),
        TileDirection.up => (
          _near(rect.bottom, from.top),
          _overlap(rect.left, rect.right, from.left, from.right),
        ),
        TileDirection.down => (
          _near(rect.top, from.bottom),
          _overlap(rect.left, rect.right, from.left, from.right),
        ),
      };
      if (touches && overlap > bestOverlap + _epsilon) {
        best = candidate;
        bestOverlap = overlap;
      }
    }
    return best;
  }

  static bool _near(double a, double b) => (a - b).abs() < _epsilon;

  static double _overlap(double start, double end, double from, double to) =>
      math.min(end, to) - math.max(start, from);
}

/// A single tile. Its [id] is unique and stable for the tile's whole life.
final class TileLeaf extends TileLayout {
  const new(this.id);

  final int id;

  @override
  bool contains(int id) => id == this.id;

  @override
  int get firstLeafId => id;

  @override
  int get lastLeafId => id;

  @override
  TileLayout split(int id, TileAxis axis, {required int newId}) =>
      id == this.id ? TileSplit(axis, [this, TileLeaf(newId)]) : this;

  @override
  TileLayout? remove(int id) => id == this.id ? null : this;

  @override
  int? neighbourOf(int id) => null;

  @override
  Iterable<MapEntry<int, TileRect>> _rects(TileRect bounds) => [
    MapEntry(id, bounds),
  ];

  @override
  List<Object?> get props => [id];
}

/// Tiles laid out along [axis], sharing the space equally.
final class TileSplit extends TileLayout {
  /// The [children] must not be modified afterwards.
  const new(this.axis, this.children)
    : assert(children.length >= 2, 'A split needs at least two children.');

  final TileAxis axis;
  final List<TileLayout> children;

  @override
  bool contains(int id) => children.any((child) => child.contains(id));

  @override
  int get firstLeafId => children.first.firstLeafId;

  @override
  int get lastLeafId => children.last.lastLeafId;

  @override
  TileLayout split(int id, TileAxis axis, {required int newId}) {
    if (!contains(id)) return this;
    return TileSplit(
      this.axis,
      List.unmodifiable([
        for (final child in children)
          if (child is TileLeaf && child.id == id && axis == this.axis) ...[
            child,
            TileLeaf(newId),
          ] else
            child.split(id, axis, newId: newId),
      ]),
    );
  }

  @override
  TileLayout? remove(int id) {
    if (!contains(id)) return this;
    final remaining = [
      for (final child in children)
        if (child.remove(id) case final kept?)
          if (kept is TileSplit && kept.axis == axis)
            ...kept.children
          else
            kept,
    ];
    return remaining.length == 1
        ? remaining.single
        : TileSplit(axis, List.unmodifiable(remaining));
  }

  @override
  int? neighbourOf(int id) {
    for (final (index, child) in children.indexed) {
      if (child is TileLeaf && child.id == id) {
        return index > 0
            ? children[index - 1].lastLeafId
            : children[index + 1].firstLeafId;
      }
      if (child.neighbourOf(id) case final neighbour?) return neighbour;
    }
    return null;
  }

  @override
  Iterable<MapEntry<int, TileRect>> _rects(TileRect bounds) sync* {
    final count = children.length;
    for (final (index, child) in children.indexed) {
      yield* child._rects(switch (axis) {
        TileAxis.row => TileRect(
          left: bounds.left + bounds.width * index / count,
          top: bounds.top,
          width: bounds.width / count,
          height: bounds.height,
        ),
        TileAxis.column => TileRect(
          left: bounds.left,
          top: bounds.top + bounds.height * index / count,
          width: bounds.width,
          height: bounds.height / count,
        ),
      });
    }
  }

  @override
  List<Object?> get props => [axis, children];
}
