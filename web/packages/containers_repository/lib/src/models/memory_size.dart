/// Converts memory sizes between bytes and the text users read and type.
///
/// Units are binary, as Docker's: `1 GB` is 1024 MB.
abstract final class MemorySize {
  /// One megabyte (MiB), in bytes.
  static const int mb = 1 << 20;

  /// One gigabyte (GiB), in bytes.
  static const int gb = 1 << 30;

  static const List<(String, int)> _units = [
    ('TB', 1 << 40),
    ('GB', gb),
    ('MB', mb),
    ('KB', 1 << 10),
  ];

  static const Map<String, int> _multipliers = {
    'k': 1 << 10,
    'm': mb,
    'g': gb,
    't': 1 << 40,
  };

  static final _pattern = RegExp(r'^(\d+(?:\.\d+)?|\.\d+)\s*([kmgt])?(i?b)?$');

  // Larger sizes would lose precision as doubles.
  static const int _maxBytes = 1 << 53;

  /// Formats [bytes] with the largest unit that divides it exactly, e.g.
  /// `512 MB`, `2 GB` or `1536 MB`.
  static String format(int bytes) {
    for (final (label, size) in _units) {
      if (bytes != 0 && bytes % size == 0) return '${bytes ~/ size} $label';
    }
    return '$bytes B';
  }

  /// Parses a size such as `512m`, `512 MB`, `1.5g` or `2GiB` into bytes.
  ///
  /// A unit is required: a number alone is refused rather than guessed, as
  /// Docker reads it as bytes where people often mean megabytes. Bytes take a
  /// `b`, as in `1073741824b`.
  /// Returns `null` when [text] is not a size, or is under one byte.
  static int? parse(String text) {
    final match = _pattern.firstMatch(text.trim().toLowerCase());
    if (match == null) return null;
    final unit = match.group(2);
    final int multiplier;
    if (unit != null) {
      multiplier = _multipliers[unit]!;
    } else if (match.group(3) == 'b') {
      multiplier = 1;
    } else {
      return null;
    }
    final bytes = double.parse(match.group(1)!) * multiplier;
    if (bytes < 1 || bytes > _maxBytes) return null;
    return bytes.floor();
  }
}
