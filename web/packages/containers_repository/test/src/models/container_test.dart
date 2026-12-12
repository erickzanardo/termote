import 'package:containers_repository/containers_repository.dart';
import 'package:test/test.dart';

void main() {
  final createdAt = DateTime.utc(2026, 12, 9, 10, 30);

  Container container({
    String id = 'abc123',
    ContainerStatus status = ContainerStatus.running,
  }) => Container(
    id: id,
    name: 'dev',
    image: 'ubuntu:24.04',
    status: status,
    createdAt: createdAt,
    memory: 1024,
  );

  group(ContainerStatus, () {
    test('fromApi maps the known statuses', () {
      expect(ContainerStatus.fromApi('running'), ContainerStatus.running);
      expect(ContainerStatus.fromApi('stopped'), ContainerStatus.stopped);
    });

    test('fromApi maps the docker stopped states to stopped', () {
      expect(ContainerStatus.fromApi('exited'), ContainerStatus.stopped);
      expect(ContainerStatus.fromApi('created'), ContainerStatus.stopped);
    });

    test('fromApi maps any other status to unknown', () {
      expect(ContainerStatus.fromApi('restarting'), ContainerStatus.unknown);
      expect(ContainerStatus.fromApi(''), ContainerStatus.unknown);
    });
  });

  group(Container, () {
    test('supports value equality', () {
      expect(container(), equals(container()));
      expect(container().hashCode, equals(container().hashCode));
      expect(container(), isNot(equals(container(id: 'other'))));
      expect(
        Container(
          id: 'abc123',
          name: 'dev',
          image: 'ubuntu:24.04',
          status: ContainerStatus.running,
          createdAt: createdAt,
        ).memory,
        equals(0),
      );
    });

    test('copyWith replaces the status', () {
      expect(
        container().copyWith(status: ContainerStatus.stopped),
        equals(container(status: ContainerStatus.stopped)),
      );
    });

    test('copyWith keeps every field when nothing is given', () {
      expect(container().copyWith(), equals(container()));
    });

    test('toString includes every field', () {
      expect(
        container().toString(),
        equals(
          'Container(id: abc123, name: dev, image: ubuntu:24.04, '
          'status: ContainerStatus.running, createdAt: $createdAt, '
          'memory: 1024)',
        ),
      );
    });
  });
}
