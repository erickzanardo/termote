import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:mocktail/mocktail.dart';
import 'package:termote_api_client/termote_api_client.dart';
import 'package:test/test.dart';

class _MockHttpClient extends Mock implements http.Client;

const _containerBody =
    '{"id":"abc123","name":"dev","image":"ubuntu:24.04",'
    '"status":"running","createdAt":"2026-12-09T10:30:00Z",'
    '"memory":1073741824}';

final _container = ContainerDto(
  id: 'abc123',
  name: 'dev',
  image: 'ubuntu:24.04',
  status: 'running',
  createdAt: DateTime.utc(2026, 12, 9, 10, 30),
  memory: 1073741824,
);

void main() {
  setUpAll(() {
    registerFallbackValue(Uri());
  });

  group('$TermoteApiClient containers', () {
    late http.Client httpClient;
    late TermoteApiClient client;

    setUp(() {
      httpClient = _MockHttpClient();
      client = TermoteApiClient(httpClient: httpClient);
    });

    void stubGet(http.Response response) {
      when(() => httpClient.get(any(), headers: any(named: 'headers')))
          .thenAnswer((_) async => response);
    }

    void stubPost(http.Response response) {
      when(
        () => httpClient.post(
          any(),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => response);
    }

    void stubDelete(http.Response response) {
      when(
        () => httpClient.delete(
          any(),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => response);
    }

    void stubPatch(http.Response response) {
      when(
        () => httpClient.patch(
          any(),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => response);
    }

    group('memoryLimits', () {
      test('gets the memory limits', () async {
        stubGet(
          http.Response(
            '{"memory":{"default":1073741824,"min":6291456,"max":0}}',
            200,
          ),
        );
        expect(
          await client.memoryLimits(),
          equals(
            const MemoryLimitsDto(
              defaultMemory: 1073741824,
              min: 6291456,
              max: 0,
            ),
          ),
        );
        verify(() => httpClient.get(Uri.parse('/api/limits'))).called(1);
      });

      test('throws MalformedResponseException on unexpected shape', () {
        stubGet(http.Response('{"memory":1}', 200));
        expect(client.memoryLimits, throwsA(isA<MalformedResponseException>()));
      });
    });

    group('updateContainerMemory', () {
      test('patches the memory as json', () async {
        stubPatch(http.Response(_containerBody, 200));
        expect(
          await client.updateContainerMemory('abc123', 1073741824),
          equals(_container),
        );
        verify(
          () => httpClient.patch(
            Uri.parse('/api/containers/abc123'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'memory': 1073741824}),
          ),
        ).called(1);
      });

      test('rejects an invalid id', () {
        expect(
          () => client.updateContainerMemory('..', 1073741824),
          throwsA(isA<ArgumentError>()),
        );
      });

      test('throws ServerException on an invalid memory', () {
        stubPatch(
          http.Response(
            '{"error":{"code":"invalid_memory",'
            '"message":"invalid memory limit: the minimum is 6 MiB"}}',
            400,
          ),
        );
        expect(
          () => client.updateContainerMemory('abc123', 1),
          throwsA(
            isA<ServerException>()
                .having((e) => e.statusCode, 'statusCode', 400)
                .having((e) => e.code, 'code', ApiErrorCodes.invalidMemory),
          ),
        );
      });
    });

    group('listContainers', () {
      test('gets the containers', () async {
        stubGet(http.Response('{"containers":[$_containerBody]}', 200));
        expect(await client.listContainers(), equals([_container]));
        verify(() => httpClient.get(Uri.parse('/api/containers'))).called(1);
      });

      test('throws MalformedResponseException on unexpected shape', () {
        stubGet(http.Response('[$_containerBody]', 200));
        expect(
          client.listContainers,
          throwsA(isA<MalformedResponseException>()),
        );
      });

      test('throws UnauthorizedException on 401', () {
        stubGet(http.Response('', 401));
        expect(client.listContainers, throwsA(isA<UnauthorizedException>()));
      });
    });

    group('createContainer', () {
      test('posts the name and image as json', () async {
        stubPost(http.Response(_containerBody, 201));
        expect(
          await client.createContainer(name: 'dev', image: 'ubuntu:24.04'),
          equals(_container),
        );
        verify(
          () => httpClient.post(
            Uri.parse('/api/containers'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'name': 'dev', 'image': 'ubuntu:24.04'}),
          ),
        ).called(1);
      });

      test('omits the image when not given', () async {
        stubPost(http.Response(_containerBody, 201));
        await client.createContainer(name: 'dev');
        verify(
          () => httpClient.post(
            Uri.parse('/api/containers'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'name': 'dev'}),
          ),
        ).called(1);
      });

      for (final image in ['', '   ']) {
        test('omits a blank image ("$image")', () async {
          stubPost(http.Response(_containerBody, 201));
          await client.createContainer(name: 'dev', image: image);
          verify(
            () => httpClient.post(
              Uri.parse('/api/containers'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({'name': 'dev'}),
            ),
          ).called(1);
        });
      }

      test('posts the memory when given', () async {
        stubPost(http.Response(_containerBody, 201));
        await client.createContainer(name: 'dev', memory: 1073741824);
        verify(
          () => httpClient.post(
            Uri.parse('/api/containers'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'name': 'dev', 'memory': 1073741824}),
          ),
        ).called(1);
      });

      test('trims the image', () async {
        stubPost(http.Response(_containerBody, 201));
        await client.createContainer(name: 'dev', image: ' ubuntu:24.04 ');
        verify(
          () => httpClient.post(
            Uri.parse('/api/containers'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'name': 'dev', 'image': 'ubuntu:24.04'}),
          ),
        ).called(1);
      });

      test('throws ServerException on name conflict', () {
        stubPost(
          http.Response(
            '{"error":{"code":"name_conflict",'
            '"message":"name already in use"}}',
            409,
          ),
        );
        expect(
          () => client.createContainer(name: 'dev'),
          throwsA(
            isA<ServerException>()
                .having((e) => e.statusCode, 'statusCode', 409)
                .having((e) => e.code, 'code', 'name_conflict')
                .having((e) => e.message, 'message', 'name already in use'),
          ),
        );
      });

      test('throws MalformedResponseException on unexpected shape', () {
        stubPost(http.Response('{"id":"abc123"}', 201));
        expect(
          () => client.createContainer(name: 'dev'),
          throwsA(isA<MalformedResponseException>()),
        );
      });
    });

    group('cloneContainer', () {
      test('posts the name as json', () async {
        stubPost(http.Response(_containerBody, 201));
        expect(
          await client.cloneContainer('abc123', name: ' dev-2 '),
          equals(_container),
        );
        verify(
          () => httpClient.post(
            Uri.parse('/api/containers/abc123/clone'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'name': 'dev-2'}),
          ),
        ).called(1);
      });

      for (final name in [null, '', '  ']) {
        test('omits the name when it is "$name"', () async {
          stubPost(http.Response(_containerBody, 201));
          await client.cloneContainer('abc123', name: name);
          verify(
            () => httpClient.post(
              Uri.parse('/api/containers/abc123/clone'),
              headers: {'Content-Type': 'application/json'},
              body: '{}',
            ),
          ).called(1);
        });
      }

      test('rejects an invalid id', () {
        expect(
          () => client.cloneContainer('..'),
          throwsA(isA<ArgumentError>()),
        );
      });

      test('throws ServerException on a name conflict', () {
        stubPost(
          http.Response(
            '{"error":{"code":"name_conflict",'
            '"message":"a container with this name already exists"}}',
            409,
          ),
        );
        expect(
          () => client.cloneContainer('abc123', name: 'dev'),
          throwsA(
            isA<ServerException>().having((e) => e.statusCode, 'status', 409),
          ),
        );
      });
    });

    group('pauseContainer', () {
      test('posts to the pause endpoint', () async {
        stubPost(http.Response('', 204));
        await client.pauseContainer('abc123');
        verify(() => httpClient.post(Uri.parse('/api/containers/abc123/pause')))
            .called(1);
      });

      test('encodes the id', () async {
        stubPost(http.Response('', 204));
        await client.pauseContainer('a/b');
        verify(() => httpClient.post(Uri.parse('/api/containers/a%2Fb/pause')))
            .called(1);
      });

      for (final id in ['', '.', '..']) {
        test('rejects the invalid id "$id"', () {
          expect(
            () => client.pauseContainer(id),
            throwsA(isA<ArgumentError>()),
          );
          verifyNever(() => httpClient.post(any()));
        });
      }

      test('accepts ids containing dots', () async {
        stubPost(http.Response('', 204));
        await client.pauseContainer('a.b');
        verify(() => httpClient.post(Uri.parse('/api/containers/a.b/pause')))
            .called(1);
      });

      test('throws ServerException on 404', () {
        stubPost(http.Response('{"error":"not found"}', 404));
        expect(
          () => client.pauseContainer('abc123'),
          throwsA(
            isA<ServerException>().having((e) => e.statusCode, 'status', 404),
          ),
        );
      });
    });

    group('resumeContainer', () {
      test('posts to the resume endpoint', () async {
        stubPost(http.Response('', 204));
        await client.resumeContainer('abc123');
        verify(
          () => httpClient.post(Uri.parse('/api/containers/abc123/resume')),
        ).called(1);
      });
    });

    group('deleteContainer', () {
      test('sends a delete request', () async {
        stubDelete(http.Response('', 204));
        await client.deleteContainer('abc123');
        verify(() => httpClient.delete(Uri.parse('/api/containers/abc123')))
            .called(1);
      });

      test('throws NetworkException when the request fails', () {
        when(
          () => httpClient.delete(
            any(),
            headers: any(named: 'headers'),
            body: any(named: 'body'),
          ),
        ).thenThrow(http.ClientException('offline'));
        expect(
          () => client.deleteContainer('abc123'),
          throwsA(isA<NetworkException>()),
        );
      });
    });
  });
}
