import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:mocktail/mocktail.dart';
import 'package:termote_api_client/termote_api_client.dart';
import 'package:test/test.dart';

class _MockHttpClient extends Mock implements http.Client;

void main() {
  setUpAll(() {
    registerFallbackValue(Uri());
  });

  group(TermoteApiClient, () {
    late http.Client httpClient;
    late TermoteApiClient client;

    setUp(() {
      httpClient = _MockHttpClient();
      client = TermoteApiClient(httpClient: httpClient);
    });

    void stubPost(http.Response response) {
      when(
        () => httpClient.post(
          any(),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => response);
    }

    void stubGet(http.Response response) {
      when(() => httpClient.get(any(), headers: any(named: 'headers')))
          .thenAnswer((_) async => response);
    }

    group('base url', () {
      test('uses relative urls by default', () async {
        stubGet(http.Response('{"username":"alice"}', 200));
        await client.me();
        verify(() => httpClient.get(Uri.parse('/api/auth/me'))).called(1);
      });

      test('resolves against a configured base url', () async {
        client = TermoteApiClient(
          httpClient: httpClient,
          baseUrl: Uri.parse('http://localhost:8080'),
        );
        stubGet(http.Response('{"username":"alice"}', 200));
        await client.me();
        verify(
          () => httpClient.get(Uri.parse('http://localhost:8080/api/auth/me')),
        ).called(1);
      });

      test('keeps the base url path', () async {
        client = TermoteApiClient(
          httpClient: httpClient,
          baseUrl: Uri.parse('https://example.com/termote'),
        );
        stubGet(http.Response('{"username":"alice"}', 200));
        await client.me();
        verify(
          () => httpClient.get(
            Uri.parse('https://example.com/termote/api/auth/me'),
          ),
        ).called(1);
      });

      test('accepts a base url with a trailing slash', () async {
        client = TermoteApiClient(
          httpClient: httpClient,
          baseUrl: Uri.parse('https://example.com/termote/'),
        );
        stubGet(http.Response('{"username":"alice"}', 200));
        await client.me();
        verify(
          () => httpClient.get(
            Uri.parse('https://example.com/termote/api/auth/me'),
          ),
        ).called(1);
      });
    });

    group('login', () {
      test('posts the credentials as json', () async {
        stubPost(http.Response('', 204));
        await client.login(username: 'alice', password: 's3cret');
        verify(
          () => httpClient.post(
            Uri.parse('/api/auth/login'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'username': 'alice', 'password': 's3cret'}),
          ),
        ).called(1);
      });

      test('throws UnauthorizedException on 401', () {
        stubPost(http.Response('{"error":"invalid credentials"}', 401));
        expect(
          () => client.login(username: 'alice', password: 'wrong'),
          throwsA(isA<UnauthorizedException>()),
        );
      });

      test('throws TooManyRequestsException on 429', () {
        stubPost(http.Response('', 429));
        expect(
          () => client.login(username: 'alice', password: 'wrong'),
          throwsA(isA<TooManyRequestsException>()),
        );
      });
    });

    group('logout', () {
      test('posts to the logout endpoint', () async {
        stubPost(http.Response('', 204));
        await client.logout();
        verify(() => httpClient.post(Uri.parse('/api/auth/logout'))).called(1);
      });
    });

    group('me', () {
      test('returns the signed in user', () async {
        stubGet(http.Response('{"username":"alice"}', 200));
        expect(await client.me(), equals(const AuthUser(username: 'alice')));
      });

      test('throws UnauthorizedException on 401', () {
        stubGet(http.Response('', 401));
        expect(client.me, throwsA(isA<UnauthorizedException>()));
      });

      test('throws MalformedResponseException on invalid json', () {
        stubGet(http.Response('not json', 200));
        expect(client.me, throwsA(isA<MalformedResponseException>()));
      });

      test('throws MalformedResponseException when body is not an object', () {
        stubGet(http.Response('[]', 200));
        expect(client.me, throwsA(isA<MalformedResponseException>()));
      });

      test('throws MalformedResponseException on unexpected shape', () {
        stubGet(http.Response('{"user":"alice"}', 200));
        expect(client.me, throwsA(isA<MalformedResponseException>()));
      });
    });

    group('errors', () {
      test('throws ServerException with the error message', () {
        stubGet(http.Response('{"error":"boom"}', 500));
        expect(
          client.me,
          throwsA(
            isA<ServerException>()
                .having((e) => e.statusCode, 'statusCode', 500)
                .having((e) => e.message, 'message', 'boom'),
          ),
        );
      });

      test('throws ServerException without message for non-json body', () {
        stubGet(http.Response('Bad Gateway', 502));
        expect(
          client.me,
          throwsA(
            isA<ServerException>()
                .having((e) => e.statusCode, 'statusCode', 502)
                .having((e) => e.message, 'message', isNull),
          ),
        );
      });

      test('throws ServerException without message for unexpected json', () {
        stubGet(http.Response('{"error":42}', 500));
        expect(
          client.me,
          throwsA(
            isA<ServerException>().having((e) => e.message, 'message', isNull),
          ),
        );
      });

      test('throws NetworkException when the request fails', () {
        final error = http.ClientException('offline');
        when(() => httpClient.get(any(), headers: any(named: 'headers')))
            .thenThrow(error);
        expect(
          client.me,
          throwsA(
            isA<NetworkException>().having((e) => e.error, 'error', error),
          ),
        );
      });
    });
  });
}
