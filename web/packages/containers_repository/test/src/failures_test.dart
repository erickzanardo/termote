import 'package:containers_repository/containers_repository.dart';
import 'package:test/test.dart';

void main() {
  group(ContainersFailure, () {
    test('toString names the failure and its error', () {
      expect(
        const ContainerNameConflictFailure('e').toString(),
        equals('ContainerNameConflictFailure(e)'),
      );
      expect(
        const InvalidContainerFailure('e').toString(),
        equals('InvalidContainerFailure(e)'),
      );
      expect(
        const ContainerImageFailure('e', notFound: true).toString(),
        equals('ContainerImageFailure(e)'),
      );
      expect(
        const ContainerNotFoundFailure('e').toString(),
        equals('ContainerNotFoundFailure(e)'),
      );
      expect(
        const ContainersUnauthorizedFailure('e').toString(),
        equals('ContainersUnauthorizedFailure(e)'),
      );
      expect(
        const ContainersNetworkFailure('e').toString(),
        equals('ContainersNetworkFailure(e)'),
      );
      expect(
        const ContainersUnknownFailure('e').toString(),
        equals('ContainersUnknownFailure(e)'),
      );
    });
  });
}
