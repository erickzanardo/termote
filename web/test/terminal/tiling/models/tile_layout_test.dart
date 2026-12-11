import 'package:flutter_test/flutter_test.dart';
import 'package:termote/terminal/terminal.dart';

TileSplit row(List<TileLayout> children) => TileSplit(TileAxis.row, children);

TileSplit column(List<TileLayout> children) =>
    TileSplit(TileAxis.column, children);

TileRect rect(double left, double top, double width, double height) =>
    TileRect(left: left, top: top, width: width, height: height);

void main() {
  group('TileRect', () {
    test('has its right and bottom edges', () {
      final tileRect = rect(0.25, 0.5, 0.5, 0.25);
      expect(tileRect.right, equals(0.75));
      expect(tileRect.bottom, equals(0.75));
    });

    test('supports value equality', () {
      expect(rect(0, 0, 1, 1), equals(TileRect.full));
      expect(rect(0, 0, 1, 0.5), isNot(equals(TileRect.full)));
    });
  });

  group('TileLeaf', () {
    const leaf = TileLeaf(0);

    test('supports value equality', () {
      expect(const TileLeaf(0), equals(leaf));
      expect(const TileLeaf(1), isNot(equals(leaf)));
    });

    test('contains only its own id', () {
      expect(leaf.contains(0), isTrue);
      expect(leaf.contains(1), isFalse);
    });

    test('is its own first and last tile', () {
      expect(leaf.firstLeafId, equals(0));
      expect(leaf.lastLeafId, equals(0));
    });

    test('takes the whole area', () {
      expect(leaf.rects(), equals({0: TileRect.full}));
    });

    group('split', () {
      test('side by side puts the new tile to the right', () {
        expect(
          leaf.split(0, TileAxis.row, newId: 1),
          equals(row(const [TileLeaf(0), TileLeaf(1)])),
        );
      });

      test('stacked puts the new tile below', () {
        expect(
          leaf.split(0, TileAxis.column, newId: 1),
          equals(column(const [TileLeaf(0), TileLeaf(1)])),
        );
      });

      test('does nothing for an unknown id', () {
        expect(leaf.split(1, TileAxis.row, newId: 2), same(leaf));
      });
    });

    group('remove', () {
      test('leaves nothing', () {
        expect(leaf.remove(0), isNull);
      });

      test('does nothing for an unknown id', () {
        expect(leaf.remove(1), same(leaf));
      });
    });

    test('has no neighbour', () {
      expect(leaf.neighbourOf(0), isNull);
    });
  });

  group('TileSplit', () {
    test('supports value equality', () {
      expect(
        row(const [TileLeaf(0), TileLeaf(1)]),
        equals(row(const [TileLeaf(0), TileLeaf(1)])),
      );
      expect(
        row(const [TileLeaf(0), TileLeaf(1)]),
        isNot(equals(column(const [TileLeaf(0), TileLeaf(1)]))),
      );
      expect(
        row(const [TileLeaf(0), TileLeaf(1)]),
        isNot(equals(row(const [TileLeaf(1), TileLeaf(0)]))),
      );
    });

    test('contains the tiles of its children', () {
      final layout = row([
        const TileLeaf(0),
        column(const [TileLeaf(1), TileLeaf(2)]),
      ]);
      expect(layout.contains(2), isTrue);
      expect(layout.contains(3), isFalse);
    });

    test('has the first and last tiles in reading order', () {
      final layout = row([
        column(const [TileLeaf(0), TileLeaf(1)]),
        column(const [TileLeaf(2), TileLeaf(3)]),
      ]);
      expect(layout.firstLeafId, equals(0));
      expect(layout.lastLeafId, equals(3));
    });

    group('split', () {
      test('adds a same-axis sibling after the tile, sharing equally', () {
        final layout = row(const [TileLeaf(0), TileLeaf(1)])
            .split(0, TileAxis.row, newId: 2);
        expect(
          layout,
          equals(row(const [TileLeaf(0), TileLeaf(2), TileLeaf(1)])),
        );
        expect(
          layout.rects(),
          equals({
            0: rect(0, 0, 1 / 3, 1),
            2: rect(1 / 3, 0, 1 / 3, 1),
            1: rect(2 / 3, 0, 1 / 3, 1),
          }),
        );
      });

      test('replaces the tile with a split on the other axis', () {
        expect(
          row(const [TileLeaf(0), TileLeaf(1)])
              .split(1, TileAxis.column, newId: 2),
          equals(
            row([
              const TileLeaf(0),
              column(const [TileLeaf(1), TileLeaf(2)]),
            ]),
          ),
        );
      });

      test('adds a sibling inside a nested split', () {
        expect(
          row([
            const TileLeaf(0),
            column(const [TileLeaf(1), TileLeaf(2)]),
          ]).split(2, TileAxis.column, newId: 3),
          equals(
            row([
              const TileLeaf(0),
              column(const [TileLeaf(1), TileLeaf(2), TileLeaf(3)]),
            ]),
          ),
        );
      });

      test('splits a tile inside a nested split', () {
        expect(
          row([
            const TileLeaf(0),
            column(const [TileLeaf(1), TileLeaf(2)]),
          ]).split(1, TileAxis.row, newId: 3),
          equals(
            row([
              const TileLeaf(0),
              column([
                row(const [TileLeaf(1), TileLeaf(3)]),
                const TileLeaf(2),
              ]),
            ]),
          ),
        );
      });

      test('does nothing for an unknown id', () {
        final layout = row(const [TileLeaf(0), TileLeaf(1)]);
        expect(layout.split(2, TileAxis.row, newId: 3), same(layout));
      });
    });

    group('remove', () {
      test('removes a tile, the others sharing its space', () {
        expect(
          row(const [TileLeaf(0), TileLeaf(1), TileLeaf(2)]).remove(1),
          equals(row(const [TileLeaf(0), TileLeaf(2)])),
        );
      });

      test('collapses a split left with one child', () {
        expect(
          row(const [TileLeaf(0), TileLeaf(1)]).remove(0),
          equals(const TileLeaf(1)),
        );
      });

      test('collapses a nested split left with one child', () {
        expect(
          row([
            const TileLeaf(0),
            column(const [TileLeaf(1), TileLeaf(2)]),
          ]).remove(2),
          equals(row(const [TileLeaf(0), TileLeaf(1)])),
        );
      });

      test('merges a collapsed split on the same axis into its parent', () {
        final layout = row([
          const TileLeaf(0),
          column([
            row(const [TileLeaf(1), TileLeaf(2)]),
            const TileLeaf(3),
          ]),
        ]).remove(3);
        expect(
          layout,
          equals(row(const [TileLeaf(0), TileLeaf(1), TileLeaf(2)])),
        );
        expect(
          layout?.split(1, TileAxis.row, newId: 4).rects().values,
          everyElement(isA<TileRect>().having((r) => r.width, 'width', 0.25)),
        );
      });

      test('does nothing for an unknown id', () {
        final layout = row(const [TileLeaf(0), TileLeaf(1)]);
        expect(layout.remove(2), same(layout));
      });
    });

    group('neighbourOf', () {
      test('is the previous sibling', () {
        expect(
          row(const [TileLeaf(0), TileLeaf(1), TileLeaf(2)]).neighbourOf(2),
          equals(1),
        );
      });

      test('is the next sibling for the first child', () {
        expect(
          row(const [TileLeaf(0), TileLeaf(1), TileLeaf(2)]).neighbourOf(0),
          equals(1),
        );
      });

      test('is the last tile of a previous sibling split', () {
        expect(
          row([
            column(const [TileLeaf(0), TileLeaf(1)]),
            const TileLeaf(2),
          ]).neighbourOf(2),
          equals(1),
        );
      });

      test('is the first tile of a next sibling split', () {
        expect(
          row([
            const TileLeaf(0),
            column(const [TileLeaf(1), TileLeaf(2)]),
          ]).neighbourOf(0),
          equals(1),
        );
      });

      test('is found inside a nested split', () {
        expect(
          row([
            const TileLeaf(0),
            column(const [TileLeaf(1), TileLeaf(2)]),
          ]).neighbourOf(2),
          equals(1),
        );
      });

      test('is null for an unknown id', () {
        expect(row(const [TileLeaf(0), TileLeaf(1)]).neighbourOf(2), isNull);
      });
    });

    test('rects of nested mixed splits, in reading order', () {
      final rects = row([
        const TileLeaf(0),
        column([
          const TileLeaf(1),
          row(const [TileLeaf(2), TileLeaf(3)]),
        ]),
      ]).rects();
      expect(
        rects,
        equals({
          0: rect(0, 0, 0.5, 1),
          1: rect(0.5, 0, 0.5, 0.5),
          2: rect(0.5, 0.5, 0.25, 0.5),
          3: rect(0.75, 0.5, 0.25, 0.5),
        }),
      );
      expect(rects.keys, orderedEquals([0, 1, 2, 3]));
    });
  });

  group('tileInDirection', () {
    group('in a 2×2 grid', () {
      // 0 2
      // 1 3
      final grid = row([
        column(const [TileLeaf(0), TileLeaf(1)]),
        column(const [TileLeaf(2), TileLeaf(3)]),
      ]);

      test('moves to each neighbour', () {
        expect(grid.tileInDirection(0, TileDirection.right), equals(2));
        expect(grid.tileInDirection(0, TileDirection.down), equals(1));
        expect(grid.tileInDirection(3, TileDirection.left), equals(1));
        expect(grid.tileInDirection(3, TileDirection.up), equals(2));
      });

      test('stops at the edges, with no wrap-around', () {
        expect(grid.tileInDirection(0, TileDirection.left), isNull);
        expect(grid.tileInDirection(0, TileDirection.up), isNull);
        expect(grid.tileInDirection(3, TileDirection.right), isNull);
        expect(grid.tileInDirection(3, TileDirection.down), isNull);
      });
    });

    group('with a tall tile on the left and two stacked on the right', () {
      final layout = row([
        const TileLeaf(0),
        column(const [TileLeaf(1), TileLeaf(2)]),
      ]);

      test('moving left from the right column reaches the tall tile', () {
        expect(layout.tileInDirection(1, TileDirection.left), equals(0));
        expect(layout.tileInDirection(2, TileDirection.left), equals(0));
      });

      test('moving right from the tall tile reaches the top-right one', () {
        expect(layout.tileInDirection(0, TileDirection.right), equals(1));
      });
    });

    test('prefers the tile with the most overlap', () {
      // 0 2
      //   3
      // 1 4
      final layout = row([
        column(const [TileLeaf(0), TileLeaf(1)]),
        column(const [TileLeaf(2), TileLeaf(3), TileLeaf(4)]),
      ]);
      expect(layout.tileInDirection(0, TileDirection.right), equals(2));
      expect(layout.tileInDirection(1, TileDirection.right), equals(4));
    });

    test('ignores tiles that only touch at a corner', () {
      // 0 1
      // 2 3
      final layout = column([
        row(const [TileLeaf(0), TileLeaf(1)]),
        row(const [TileLeaf(2), TileLeaf(3)]),
      ]);
      expect(layout.tileInDirection(0, TileDirection.down), equals(2));
      expect(layout.tileInDirection(1, TileDirection.left), equals(0));
    });

    test('is null for an unknown id', () {
      expect(const TileLeaf(0).tileInDirection(1, TileDirection.left), isNull);
    });
  });
}
