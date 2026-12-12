import 'package:termote_api_client/termote_api_client.dart';
import 'package:test/test.dart';

void main() {
  Map<String, dynamic> limitsJson() => {
    'memory': {'default': 1024, 'min': 6, 'max': 4096},
  };

  const limits = MemoryLimitsDto(defaultMemory: 1024, min: 6, max: 4096);

  group(MemoryLimitsDto, () {
    test('supports value equality', () {
      expect(
        limits,
        equals(const MemoryLimitsDto(defaultMemory: 1024, min: 6, max: 4096)),
      );
      expect(
        limits.hashCode,
        equals(
          const MemoryLimitsDto(
            defaultMemory: 1024,
            min: 6,
            max: 4096,
          ).hashCode,
        ),
      );
      expect(
        limits,
        isNot(equals(const MemoryLimitsDto(defaultMemory: 0, min: 6, max: 0))),
      );
    });

    test('fromJson parses every field', () {
      expect(MemoryLimitsDto.fromJson(limitsJson()), equals(limits));
    });

    test('fromJson throws FormatException when memory is missing', () {
      expect(
        () => MemoryLimitsDto.fromJson(const {}),
        throwsA(isA<FormatException>()),
      );
    });

    for (final key in ['default', 'min', 'max']) {
      test('fromJson throws FormatException when $key is missing', () {
        final json = limitsJson();
        (json['memory'] as Map<String, dynamic>).remove(key);
        expect(
          () => MemoryLimitsDto.fromJson(json),
          throwsA(isA<FormatException>()),
        );
      });
    }

    test('toString includes every field', () {
      expect(
        limits.toString(),
        equals('MemoryLimitsDto(defaultMemory: 1024, min: 6, max: 4096)'),
      );
    });
  });
}
