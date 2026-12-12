import 'package:containers_repository/containers_repository.dart';
import 'package:test/test.dart';

void main() {
  group(MemorySize, () {
    group('format', () {
      for (final (bytes, text) in [
        (512 * MemorySize.mb, '512 MB'),
        (MemorySize.gb, '1 GB'),
        (2 * MemorySize.gb, '2 GB'),
        (1536 * MemorySize.mb, '1536 MB'),
        (1 << 40, '1 TB'),
        (6 << 10, '6 KB'),
        (1000, '1000 B'),
        (0, '0 B'),
      ]) {
        test('formats $bytes as $text', () {
          expect(MemorySize.format(bytes), equals(text));
        });
      }
    });

    group('parse', () {
      for (final (text, bytes) in [
        ('512m', 512 * MemorySize.mb),
        ('512 MB', 512 * MemorySize.mb),
        ('512MiB', 512 * MemorySize.mb),
        (' 2G ', 2 * MemorySize.gb),
        ('1.5g', 1536 * MemorySize.mb),
        ('.5g', 512 * MemorySize.mb),
        ('1t', 1 << 40),
        ('64k', 64 << 10),
        ('1048576b', MemorySize.mb),
      ]) {
        test('parses "$text"', () {
          expect(MemorySize.parse(text), equals(bytes));
        });
      }

      for (final text in [
        '',
        'lots',
        '-1g',
        '1x',
        '1ib',
        '1..5g',
        '0',
        '256',
        '1073741824',
        '0m',
        '0.5b',
        '1g 2',
        '99999999t',
      ]) {
        test('rejects "$text"', () {
          expect(MemorySize.parse(text), isNull);
        });
      }

      test('round trips with format', () {
        for (final bytes in [6 * MemorySize.mb, 3 * MemorySize.gb, 1000]) {
          expect(MemorySize.parse(MemorySize.format(bytes)), equals(bytes));
        }
      });
    });
  });
}
