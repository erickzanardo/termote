import 'package:termote_api_client/termote_api_client.dart';
import 'package:test/test.dart';

void main() {
  final createdAt = DateTime.utc(2026, 12, 9, 10, 30);

  Map<String, dynamic> containerJson({String id = 'abc123'}) => {
    'id': id,
    'name': 'dev',
    'image': 'ubuntu:24.04',
    'status': 'running',
    'createdAt': '2026-12-09T10:30:00Z',
    'memory': 1073741824,
  };

  ContainerDto container({String id = 'abc123'}) => ContainerDto(
    id: id,
    name: 'dev',
    image: 'ubuntu:24.04',
    status: 'running',
    createdAt: createdAt,
    memory: 1073741824,
  );

  group(ContainerDto, () {
    test('supports value equality', () {
      expect(container(), equals(container()));
      expect(container().hashCode, equals(container().hashCode));
      expect(container(), isNot(equals(container(id: 'other'))));
    });

    test('fromJson parses every field', () {
      expect(ContainerDto.fromJson(containerJson()), equals(container()));
    });

    for (final key in [
      'id',
      'name',
      'image',
      'status',
      'createdAt',
      'memory',
    ]) {
      test('fromJson throws FormatException when $key is missing', () {
        final json = containerJson()..remove(key);
        expect(
          () => ContainerDto.fromJson(json),
          throwsA(isA<FormatException>()),
        );
      });
    }

    test('fromJson throws FormatException when memory is not an int', () {
      final json = containerJson()..['memory'] = '1g';
      expect(
        () => ContainerDto.fromJson(json),
        throwsA(isA<FormatException>()),
      );
    });

    test('fromJson throws FormatException on an invalid date', () {
      final json = containerJson()..['createdAt'] = 'yesterday';
      expect(
        () => ContainerDto.fromJson(json),
        throwsA(isA<FormatException>()),
      );
    });

    for (final date in ['2026-12-09T10:30:00', '2026-12-09']) {
      test('fromJson throws FormatException without a timezone ($date)', () {
        final json = containerJson()..['createdAt'] = date;
        expect(
          () => ContainerDto.fromJson(json),
          throwsA(isA<FormatException>()),
        );
      });
    }

    test('fromJson accepts an offset and normalizes to utc', () {
      final json = containerJson()..['createdAt'] = '2026-12-09T07:30:00-03:00';
      expect(ContainerDto.fromJson(json), equals(container()));
    });

    test('toJson round trips', () {
      expect(ContainerDto.fromJson(container().toJson()), equals(container()));
    });

    test('toString includes every field', () {
      expect(
        container().toString(),
        equals(
          'ContainerDto(id: abc123, name: dev, image: ubuntu:24.04, '
          'status: running, createdAt: $createdAt, memory: 1073741824)',
        ),
      );
    });

    group('listFromJson', () {
      test('parses the containers', () {
        expect(
          ContainerDto.listFromJson({
            'containers': [containerJson(), containerJson(id: 'def456')],
          }),
          equals([container(), container(id: 'def456')]),
        );
      });

      test('parses an empty list', () {
        expect(ContainerDto.listFromJson({'containers': <dynamic>[]}), isEmpty);
      });

      test('throws FormatException when containers is missing', () {
        expect(
          () => ContainerDto.listFromJson({}),
          throwsA(isA<FormatException>()),
        );
      });

      test('throws FormatException when an item is not an object', () {
        expect(
          () => ContainerDto.listFromJson({
            'containers': ['abc123'],
          }),
          throwsA(isA<FormatException>()),
        );
      });
    });
  });
}
