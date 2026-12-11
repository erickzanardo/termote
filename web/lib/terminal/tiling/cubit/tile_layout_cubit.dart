import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:termote/terminal/tiling/models/models.dart';

part 'tile_layout_state.dart';

/// The terminal tiles and which one has the focus.
///
/// It starts with a single focused tile. Tile ids come from a counter that
/// never restarts, so an id is never reused, even after [reset].
class TileLayoutCubit extends Cubit<TileLayoutState> {
  new() : super(const TileLayoutState(layout: TileLeaf(0), focusedId: 0));

  var _nextId = 1;

  /// Splits the focused tile along [axis]. The new tile goes after it, to
  /// its right or below it, and gets the focus.
  ///
  /// Does nothing when there are no tiles.
  void split(TileAxis axis) {
    final TileLayoutState(:layout, :focusedId) = state;
    if (layout == null || focusedId == null) return;
    final newId = _nextId++;
    emit(
      TileLayoutState(
        layout: layout.split(focusedId, axis, newId: newId),
        focusedId: newId,
      ),
    );
  }

  /// Closes the tile [id].
  ///
  /// When it had the focus, the focus moves to its previous sibling, or to
  /// its next one when it had none. Closing the last tile leaves no tiles.
  /// Does nothing when there is no tile [id].
  void closeTile(int id) {
    final TileLayoutState(:layout, :focusedId) = state;
    if (layout == null || !layout.contains(id)) return;
    emit(
      TileLayoutState(
        layout: layout.remove(id),
        focusedId: id == focusedId ? layout.neighbourOf(id) : focusedId,
      ),
    );
  }

  /// Focuses the tile [id], for example when it is clicked.
  ///
  /// Does nothing when there is no tile [id].
  void focus(int id) {
    final layout = state.layout;
    if (layout == null || !layout.contains(id)) return;
    emit(TileLayoutState(layout: layout, focusedId: id));
  }

  /// Moves the focus to the tile next to the focused one in [direction].
  ///
  /// Does nothing at the edge of the layout, see
  /// [TileLayout.tileInDirection].
  void focusDirection(TileDirection direction) {
    final TileLayoutState(:layout, :focusedId) = state;
    if (layout == null || focusedId == null) return;
    final target = layout.tileInDirection(focusedId, direction);
    if (target == null) return;
    emit(TileLayoutState(layout: layout, focusedId: target));
  }

  /// Starts over with a single, new, focused tile.
  void reset() {
    final id = _nextId++;
    emit(TileLayoutState(layout: TileLeaf(id), focusedId: id));
  }
}
