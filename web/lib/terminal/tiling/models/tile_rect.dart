import 'package:equatable/equatable.dart';

/// A tile's place in the layout, as fractions (0..1) of the whole area.
final class TileRect extends Equatable {
  const new({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });

  /// The whole area.
  static const full = TileRect(left: 0, top: 0, width: 1, height: 1);

  final double left;
  final double top;
  final double width;
  final double height;

  double get right => left + width;
  double get bottom => top + height;

  @override
  List<Object?> get props => [left, top, width, height];
}
