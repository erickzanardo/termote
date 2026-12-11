import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:termote/terminal/terminal.dart';

TileSplit row(List<TileLayout> children) => TileSplit(TileAxis.row, children);

TileSplit column(List<TileLayout> children) =>
    TileSplit(TileAxis.column, children);

void main() {
  group('TileLayoutCubit', () {
    const empty = TileLayoutState();

    test('initial state is a single focused tile', () {
      expect(
        TileLayoutCubit().state,
        equals(const TileLayoutState(layout: TileLeaf(0), focusedId: 0)),
      );
    });

    group('split', () {
      blocTest<TileLayoutCubit, TileLayoutState>(
        'puts the new tile after the focused one and focuses it',
        build: TileLayoutCubit.new,
        act: (cubit) => cubit
          ..split(TileAxis.row)
          ..split(TileAxis.column),
        expect: () => [
          TileLayoutState(
            layout: row(const [TileLeaf(0), TileLeaf(1)]),
            focusedId: 1,
          ),
          TileLayoutState(
            layout: row([
              const TileLeaf(0),
              column(const [TileLeaf(1), TileLeaf(2)]),
            ]),
            focusedId: 2,
          ),
        ],
      );

      blocTest<TileLayoutCubit, TileLayoutState>(
        'adds a same-axis sibling right after the focused tile',
        build: TileLayoutCubit.new,
        act: (cubit) => cubit
          ..split(TileAxis.row)
          ..focus(0)
          ..split(TileAxis.row),
        skip: 2,
        expect: () => [
          TileLayoutState(
            layout: row(const [TileLeaf(0), TileLeaf(2), TileLeaf(1)]),
            focusedId: 2,
          ),
        ],
      );

      blocTest<TileLayoutCubit, TileLayoutState>(
        'does nothing when there are no tiles',
        build: TileLayoutCubit.new,
        seed: () => empty,
        act: (cubit) => cubit.split(TileAxis.row),
        expect: () => <TileLayoutState>[],
      );
    });

    group('closeTile', () {
      blocTest<TileLayoutCubit, TileLayoutState>(
        'focuses the previous sibling of the closed tile',
        build: TileLayoutCubit.new,
        act: (cubit) => cubit
          ..split(TileAxis.row)
          ..split(TileAxis.row)
          ..closeTile(2),
        skip: 2,
        expect: () => [
          TileLayoutState(
            layout: row(const [TileLeaf(0), TileLeaf(1)]),
            focusedId: 1,
          ),
        ],
      );

      blocTest<TileLayoutCubit, TileLayoutState>(
        'focuses the next sibling when the closed tile was the first',
        build: TileLayoutCubit.new,
        act: (cubit) => cubit
          ..split(TileAxis.row)
          ..split(TileAxis.row)
          ..focus(0)
          ..closeTile(0),
        skip: 3,
        expect: () => [
          TileLayoutState(
            layout: row(const [TileLeaf(1), TileLeaf(2)]),
            focusedId: 1,
          ),
        ],
      );

      blocTest<TileLayoutCubit, TileLayoutState>(
        'collapses a split left with one child',
        build: TileLayoutCubit.new,
        act: (cubit) => cubit
          ..split(TileAxis.row)
          ..split(TileAxis.column)
          ..closeTile(2),
        skip: 2,
        expect: () => [
          TileLayoutState(
            layout: row(const [TileLeaf(0), TileLeaf(1)]),
            focusedId: 1,
          ),
        ],
      );

      blocTest<TileLayoutCubit, TileLayoutState>(
        'keeps the focus when the closed tile was not focused',
        build: TileLayoutCubit.new,
        act: (cubit) => cubit
          ..split(TileAxis.row)
          ..split(TileAxis.row)
          ..closeTile(0),
        skip: 2,
        expect: () => [
          TileLayoutState(
            layout: row(const [TileLeaf(1), TileLeaf(2)]),
            focusedId: 2,
          ),
        ],
      );

      blocTest<TileLayoutCubit, TileLayoutState>(
        'leaves no tiles when closing the last one',
        build: TileLayoutCubit.new,
        act: (cubit) => cubit.closeTile(0),
        expect: () => [empty],
      );

      blocTest<TileLayoutCubit, TileLayoutState>(
        'does nothing for an unknown id',
        build: TileLayoutCubit.new,
        act: (cubit) => cubit.closeTile(1),
        expect: () => <TileLayoutState>[],
      );

      blocTest<TileLayoutCubit, TileLayoutState>(
        'does nothing when there are no tiles',
        build: TileLayoutCubit.new,
        seed: () => empty,
        act: (cubit) => cubit.closeTile(0),
        expect: () => <TileLayoutState>[],
      );
    });

    group('focus', () {
      blocTest<TileLayoutCubit, TileLayoutState>(
        'focuses the tile',
        build: TileLayoutCubit.new,
        act: (cubit) => cubit
          ..split(TileAxis.row)
          ..focus(0),
        skip: 1,
        expect: () => [
          TileLayoutState(
            layout: row(const [TileLeaf(0), TileLeaf(1)]),
            focusedId: 0,
          ),
        ],
      );

      blocTest<TileLayoutCubit, TileLayoutState>(
        'does nothing for an unknown id',
        build: TileLayoutCubit.new,
        act: (cubit) => cubit.focus(1),
        expect: () => <TileLayoutState>[],
      );

      blocTest<TileLayoutCubit, TileLayoutState>(
        'does nothing when there are no tiles',
        build: TileLayoutCubit.new,
        seed: () => empty,
        act: (cubit) => cubit.focus(0),
        expect: () => <TileLayoutState>[],
      );
    });

    group('focusDirection', () {
      // 0 2
      // 1 3
      final grid = row([
        column(const [TileLeaf(0), TileLeaf(1)]),
        column(const [TileLeaf(2), TileLeaf(3)]),
      ]);

      blocTest<TileLayoutCubit, TileLayoutState>(
        'moves around a 2×2 grid',
        build: TileLayoutCubit.new,
        seed: () => TileLayoutState(layout: grid, focusedId: 0),
        act: (cubit) => cubit
          ..focusDirection(TileDirection.right)
          ..focusDirection(TileDirection.down)
          ..focusDirection(TileDirection.left)
          ..focusDirection(TileDirection.up),
        expect: () => [
          TileLayoutState(layout: grid, focusedId: 2),
          TileLayoutState(layout: grid, focusedId: 3),
          TileLayoutState(layout: grid, focusedId: 1),
          TileLayoutState(layout: grid, focusedId: 0),
        ],
      );

      blocTest<TileLayoutCubit, TileLayoutState>(
        'does nothing at the edge',
        build: TileLayoutCubit.new,
        seed: () => TileLayoutState(layout: grid, focusedId: 0),
        act: (cubit) => cubit
          ..focusDirection(TileDirection.left)
          ..focusDirection(TileDirection.up),
        expect: () => <TileLayoutState>[],
      );

      final uneven = row([
        const TileLeaf(0),
        column(const [TileLeaf(1), TileLeaf(2)]),
      ]);

      blocTest<TileLayoutCubit, TileLayoutState>(
        'moves between a tall tile and two stacked ones',
        build: TileLayoutCubit.new,
        seed: () => TileLayoutState(layout: uneven, focusedId: 2),
        act: (cubit) => cubit
          ..focusDirection(TileDirection.left)
          ..focusDirection(TileDirection.right),
        expect: () => [
          TileLayoutState(layout: uneven, focusedId: 0),
          TileLayoutState(layout: uneven, focusedId: 1),
        ],
      );

      blocTest<TileLayoutCubit, TileLayoutState>(
        'does nothing when there are no tiles',
        build: TileLayoutCubit.new,
        seed: () => empty,
        act: (cubit) => cubit.focusDirection(TileDirection.left),
        expect: () => <TileLayoutState>[],
      );
    });

    group('reset', () {
      blocTest<TileLayoutCubit, TileLayoutState>(
        'starts over with a single tile that has a new id',
        build: TileLayoutCubit.new,
        act: (cubit) => cubit
          ..split(TileAxis.row)
          ..closeTile(0)
          ..closeTile(1)
          ..reset(),
        skip: 3,
        expect: () => [
          const TileLayoutState(layout: TileLeaf(2), focusedId: 2),
        ],
      );
    });
  });
}
