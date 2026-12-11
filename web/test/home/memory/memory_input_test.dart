import 'package:containers_repository/containers_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:termote/home/home.dart';

void main() {
  group('validateMemory', () {
    const limits = MemoryLimits(
      defaultMemory: MemorySize.gb,
      min: 6 * MemorySize.mb,
      max: 4 * MemorySize.gb,
    );

    test('accepts sizes within the limits', () {
      expect(validateMemory('6m', limits), isNull);
      expect(validateMemory('2 GB', limits), isNull);
      expect(validateMemory('4g', limits), isNull);
    });

    test('rejects text that is not a size', () {
      expect(validateMemory('lots', limits), MemoryInputError.invalid);
      expect(validateMemory('', limits), MemoryInputError.invalid);
    });

    test('rejects sizes below the minimum', () {
      expect(validateMemory('5m', limits), MemoryInputError.tooSmall);
    });

    test('rejects sizes above the maximum', () {
      expect(validateMemory('5g', limits), MemoryInputError.tooLarge);
    });

    test('accepts any size from the minimum without a maximum', () {
      expect(validateMemory('1t', MemoryLimits.fallback), isNull);
    });
  });
}
