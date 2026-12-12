import 'package:containers_repository/containers_repository.dart';
import 'package:mocktail/mocktail.dart';
import 'package:termote_api_client/termote_api_client.dart';
import 'package:test/test.dart';

class _MockTermoteApiClient extends Mock implements TermoteApiClient;

final _createdAt = DateTime.utc(2026, 12, 9, 10, 30);

ContainerDto _dto({String id = 'abc123', String status = 'running'}) =>
    ContainerDto(
      id: id,
      name: 'dev',
      image: 'ubuntu:24.04',
      status: status,
      createdAt: _createdAt,
      memory: 1073741824,
    );

Container _container({
  String id = 'abc123',
  ContainerStatus status = ContainerStatus.running,
}) => Container(
  id: id,
  name: 'dev',
  image: 'ubuntu:24.04',
  status: status,
  createdAt: _createdAt,
  memory: 1073741824,
);

void main() {
  group(ContainersRepository, () {
    late TermoteApiClient apiClient;
    late ContainersRepository repository;

    setUp(() {
      apiClient = _MockTermoteApiClient();
      repository = ContainersRepository(apiClient: apiClient);
    });

    group('listContainers', () {
      test('maps the api containers to domain containers', () async {
        when(() => apiClient.listContainers()).thenAnswer(
          (_) async => [
            _dto(),
            _dto(id: 'def456', status: 'stopped'),
            _dto(id: 'ghi789', status: 'restarting'),
          ],
        );
        expect(
          await repository.listContainers(),
          equals([
            _container(),
            _container(id: 'def456', status: ContainerStatus.stopped),
            _container(id: 'ghi789', status: ContainerStatus.unknown),
          ]),
        );
      });

      test('throws ContainersUnauthorizedFailure on 401', () {
        const error = UnauthorizedException();
        when(() => apiClient.listContainers()).thenThrow(error);
        expect(
          repository.listContainers,
          throwsA(
            isA<ContainersUnauthorizedFailure>().having(
              (f) => f.error,
              'error',
              error,
            ),
          ),
        );
      });

      test('throws ContainersNetworkFailure when offline', () {
        when(() => apiClient.listContainers())
            .thenThrow(const NetworkException('offline'));
        expect(
          repository.listContainers,
          throwsA(isA<ContainersNetworkFailure>()),
        );
      });

      test('throws ContainersUnknownFailure on a server error', () {
        when(() => apiClient.listContainers())
            .thenThrow(const ServerException(statusCode: 500));
        expect(
          repository.listContainers,
          throwsA(isA<ContainersUnknownFailure>()),
        );
      });

      test('throws ContainersUnknownFailure on a malformed response', () {
        when(() => apiClient.listContainers())
            .thenThrow(const MalformedResponseException('bad'));
        expect(
          repository.listContainers,
          throwsA(isA<ContainersUnknownFailure>()),
        );
      });
    });

    group('createContainer', () {
      test('creates the container and maps it', () async {
        when(
          () => apiClient.createContainer(name: 'dev', image: 'ubuntu:24.04'),
        ).thenAnswer((_) async => _dto());
        expect(
          await repository.createContainer(name: 'dev', image: 'ubuntu:24.04'),
          equals(_container()),
        );
      });

      test('passes the memory', () async {
        when(() => apiClient.createContainer(name: 'dev', memory: 1024))
            .thenAnswer((_) async => _dto());
        await repository.createContainer(name: 'dev', memory: 1024);
        verify(() => apiClient.createContainer(name: 'dev', memory: 1024))
            .called(1);
      });

      test('passes no image when not given', () async {
        when(() => apiClient.createContainer(name: 'dev'))
            .thenAnswer((_) async => _dto());
        await repository.createContainer(name: 'dev');
        verify(() => apiClient.createContainer(name: 'dev')).called(1);
      });

      test('throws ContainerNameConflictFailure on 409', () {
        when(() => apiClient.createContainer(name: 'dev'))
            .thenThrow(const ServerException(statusCode: 409));
        expect(
          () => repository.createContainer(name: 'dev'),
          throwsA(isA<ContainerNameConflictFailure>()),
        );
      });

      for (final (code, notFound) in [
        (ApiErrorCodes.imageNotFound, true),
        (ApiErrorCodes.imagePullFailed, false),
      ]) {
        test('throws ContainerImageFailure on $code', () {
          when(() => apiClient.createContainer(name: 'dev')).thenThrow(
            ServerException(statusCode: 422, code: code, message: 'img'),
          );
          expect(
            () => repository.createContainer(name: 'dev'),
            throwsA(
              isA<ContainerImageFailure>()
                  .having((f) => f.notFound, 'notFound', notFound)
                  .having((f) => f.message, 'message', 'img'),
            ),
          );
        });
      }

      test('throws InvalidContainerFailure with the message on 400', () {
        when(() => apiClient.createContainer(name: '!')).thenThrow(
          const ServerException(statusCode: 400, message: 'invalid name'),
        );
        expect(
          () => repository.createContainer(name: '!'),
          throwsA(
            isA<InvalidContainerFailure>().having(
              (f) => f.message,
              'message',
              'invalid name',
            ),
          ),
        );
      });
    });

    group('memoryLimits', () {
      test('maps the api limits', () async {
        when(() => apiClient.memoryLimits()).thenAnswer(
          (_) async =>
              const MemoryLimitsDto(defaultMemory: 1024, min: 6, max: 4096),
        );
        expect(
          await repository.memoryLimits(),
          equals(const MemoryLimits(defaultMemory: 1024, min: 6, max: 4096)),
        );
      });

      test('throws ContainersNetworkFailure when offline', () {
        when(() => apiClient.memoryLimits())
            .thenThrow(const NetworkException('offline'));
        expect(
          repository.memoryLimits,
          throwsA(isA<ContainersNetworkFailure>()),
        );
      });
    });

    group('updateContainerMemory', () {
      test('updates the memory and maps the container', () async {
        when(() => apiClient.updateContainerMemory('abc123', 1073741824))
            .thenAnswer((_) async => _dto());
        expect(
          await repository.updateContainerMemory('abc123', 1073741824),
          equals(_container()),
        );
      });

      test('throws InvalidContainerFailure with the message on 400', () {
        when(() => apiClient.updateContainerMemory('abc123', 1)).thenThrow(
          const ServerException(
            statusCode: 400,
            code: ApiErrorCodes.invalidMemory,
            message: 'too small',
          ),
        );
        expect(
          () => repository.updateContainerMemory('abc123', 1),
          throwsA(
            isA<InvalidContainerFailure>().having(
              (f) => f.message,
              'message',
              'too small',
            ),
          ),
        );
      });

      test('throws ContainersUnknownFailure on 409', () {
        when(() => apiClient.updateContainerMemory('abc123', 1))
            .thenThrow(const ServerException(statusCode: 409));
        expect(
          () => repository.updateContainerMemory('abc123', 1),
          throwsA(isA<ContainersUnknownFailure>()),
        );
      });
    });

    group('cloneContainer', () {
      test('clones the container and maps the copy', () async {
        when(() => apiClient.cloneContainer('abc123', name: 'dev-2'))
            .thenAnswer((_) async => _dto());
        expect(
          await repository.cloneContainer('abc123', name: 'dev-2'),
          equals(_container()),
        );
      });

      test('clones without a name', () async {
        when(() => apiClient.cloneContainer('abc123'))
            .thenAnswer((_) async => _dto());
        await repository.cloneContainer('abc123');
        verify(() => apiClient.cloneContainer('abc123')).called(1);
      });

      test('throws ContainerNameConflictFailure on 409', () {
        when(() => apiClient.cloneContainer('abc123', name: 'dev'))
            .thenThrow(const ServerException(statusCode: 409));
        expect(
          () => repository.cloneContainer('abc123', name: 'dev'),
          throwsA(isA<ContainerNameConflictFailure>()),
        );
      });

      test('throws ContainerNotFoundFailure on 404', () {
        when(() => apiClient.cloneContainer('abc123'))
            .thenThrow(const ServerException(statusCode: 404));
        expect(
          () => repository.cloneContainer('abc123'),
          throwsA(isA<ContainerNotFoundFailure>()),
        );
      });
    });

    group('pauseContainer', () {
      test('pauses the container', () async {
        when(() => apiClient.pauseContainer('abc123')).thenAnswer((_) async {});
        await repository.pauseContainer('abc123');
        verify(() => apiClient.pauseContainer('abc123')).called(1);
      });

      test('throws ContainerNotFoundFailure on 404', () {
        when(() => apiClient.pauseContainer('abc123'))
            .thenThrow(const ServerException(statusCode: 404));
        expect(
          () => repository.pauseContainer('abc123'),
          throwsA(isA<ContainerNotFoundFailure>()),
        );
      });
    });

    group('pauseContainer conflicts', () {
      test('throws ContainersUnknownFailure on 409', () {
        when(() => apiClient.pauseContainer('abc123'))
            .thenThrow(const ServerException(statusCode: 409));
        expect(
          () => repository.pauseContainer('abc123'),
          throwsA(isA<ContainersUnknownFailure>()),
        );
      });
    });

    group('resumeContainer', () {
      test('resumes the container', () async {
        when(() => apiClient.resumeContainer('abc123'))
            .thenAnswer((_) async {});
        await repository.resumeContainer('abc123');
        verify(() => apiClient.resumeContainer('abc123')).called(1);
      });

      test('throws ContainerNotFoundFailure on 404', () {
        when(() => apiClient.resumeContainer('abc123'))
            .thenThrow(const ServerException(statusCode: 404));
        expect(
          () => repository.resumeContainer('abc123'),
          throwsA(isA<ContainerNotFoundFailure>()),
        );
      });
    });

    group('deleteContainer', () {
      test('deletes the container', () async {
        when(() => apiClient.deleteContainer('abc123'))
            .thenAnswer((_) async {});
        await repository.deleteContainer('abc123');
        verify(() => apiClient.deleteContainer('abc123')).called(1);
      });

      test('throws ContainersUnknownFailure on 409', () {
        when(() => apiClient.deleteContainer('abc123'))
            .thenThrow(const ServerException(statusCode: 409));
        expect(
          () => repository.deleteContainer('abc123'),
          throwsA(isA<ContainersUnknownFailure>()),
        );
      });

      test('throws ContainerNotFoundFailure on 404', () {
        when(() => apiClient.deleteContainer('abc123'))
            .thenThrow(const ServerException(statusCode: 404));
        expect(
          () => repository.deleteContainer('abc123'),
          throwsA(isA<ContainerNotFoundFailure>()),
        );
      });
    });
  });
}
