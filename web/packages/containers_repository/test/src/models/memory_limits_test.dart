import 'package:containers_repository/containers_repository.dart';
import 'package:test/test.dart';

void main() {
  group(MemoryLimits, () {
    const limits = MemoryLimits(defaultMemory: 1024, min: 6, max: 4096);

    test('supports value equality', () {
      expect(
        limits,
        equals(const MemoryLimits(defaultMemory: 1024, min: 6, max: 4096)),
      );
      expect(
        limits.hashCode,
        equals(
          const MemoryLimits(defaultMemory: 1024, min: 6, max: 4096).hashCode,
        ),
      );
      expect(
        limits,
        isNot(equals(const MemoryLimits(defaultMemory: 0, min: 6))),
      );
    });

    test('fallback has Docker minimum, no maximum and no default', () {
      expect(MemoryLimits.fallback.defaultMemory, equals(0));
      expect(MemoryLimits.fallback.min, equals(6 << 20));
      expect(MemoryLimits.fallback.max, equals(0));
    });

    test('accepts values within the limits', () {
      expect(limits.accepts(5), isFalse);
      expect(limits.accepts(6), isTrue);
      expect(limits.accepts(4096), isTrue);
      expect(limits.accepts(4097), isFalse);
    });

    test('accepts any value from the minimum without a maximum', () {
      expect(MemoryLimits.fallback.accepts(1 << 50), isTrue);
    });

    test('toString includes every field', () {
      expect(
        limits.toString(),
        equals('MemoryLimits(defaultMemory: 1024, min: 6, max: 4096)'),
      );
    });
  });
}
