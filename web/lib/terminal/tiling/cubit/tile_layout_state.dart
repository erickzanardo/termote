part of 'tile_layout_cubit.dart';

final class TileLayoutState extends Equatable {
  const new({this.layout, this.focusedId});

  /// The tiles, or `null` once the last tile is closed.
  final TileLayout? layout;

  /// The id of the focused tile, set whenever [layout] is.
  final int? focusedId;

  @override
  List<Object?> get props => [layout, focusedId];
}
