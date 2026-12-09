import 'dart:io';

import 'package:mocktail/mocktail.dart';
import 'package:termote_api_client/termote_api_client.dart';
import 'package:test/test.dart';

class _MockWebSocketChannel extends Mock implements WebSocketChannel;

class _MockTermoteApiClient extends Mock implements TermoteApiClient;

void main() {
  group(TerminalSocketClient, () {
    late WebSocketChannel channel;
    late List<Uri> connectedUris;
    late TerminalSocketClient client;

    TerminalSocketClient buildClient({Uri? baseUrl}) => TerminalSocketClient(
      baseUrl: baseUrl,
      channelFactory: (uri) {
        connectedUris.add(uri);
        return channel;
      },
    );

    setUp(() {
      channel = _MockWebSocketChannel();
      when(() => channel.ready).thenAnswer((_) async {});
      connectedUris = [];
      client = buildClient(baseUrl: Uri.parse('https://termote.example.com'));
    });

    group('terminalUri', () {
      test('uses wss for an https origin', () {
        expect(
          client.terminalUri('abc'),
          Uri.parse('wss://termote.example.com/api/containers/abc/terminal'),
        );
      });

      test('uses ws for an http origin', () {
        client = buildClient(baseUrl: Uri.parse('http://localhost:8080'));
        expect(
          client.terminalUri('abc'),
          Uri.parse('ws://localhost:8080/api/containers/abc/terminal'),
        );
      });

      test('keeps a ws or wss base url', () {
        expect(
          buildClient(baseUrl: Uri.parse('ws://h')).terminalUri('a').scheme,
          'ws',
        );
        expect(
          buildClient(baseUrl: Uri.parse('wss://h')).terminalUri('a').scheme,
          'wss',
        );
      });

      test('keeps the base url path', () {
        client = buildClient(baseUrl: Uri.parse('https://h/termote'));
        expect(
          client.terminalUri('abc'),
          Uri.parse('wss://h/termote/api/containers/abc/terminal'),
        );
      });

      test('encodes the container id', () {
        expect(
          client.terminalUri('a/b c').path,
          '/api/containers/a%2Fb%20c/terminal',
        );
      });

      test('adds the initial size as query parameters', () {
        expect(client.terminalUri('abc', cols: 120, rows: 40).queryParameters, {
          'cols': '120',
          'rows': '40',
        });
        expect(client.terminalUri('abc', cols: 120).queryParameters, {
          'cols': '120',
        });
        expect(client.terminalUri('abc').hasQuery, isFalse);
      });

      test('defaults to the origin of the page', () {
        client = buildClient();
        final uri = client.terminalUri('abc');
        final page = Uri.base;
        expect(uri.scheme, page.scheme == 'https' ? 'wss' : 'ws');
        expect(uri.host, page.host);
        expect(uri.path, '/api/containers/abc/terminal');
      });

      test('keeps the port of the page origin', () {
        // Uri.base cannot be changed in tests, so this goes through baseUrl
        // to cover the same normalization.
        client = buildClient(baseUrl: Uri.parse('http://localhost:3000/'));
        expect(client.terminalUri('abc').port, 3000);
      });
    });

    group('connect', () {
      test('opens the terminal url and returns the ready channel', () async {
        expect(await client.connect('abc', cols: 80, rows: 24), channel);
        expect(connectedUris, [
          Uri.parse(
            'wss://termote.example.com/api/containers/abc/terminal'
            '?cols=80&rows=24',
          ),
        ]);
        verify(() => channel.ready).called(1);
      });

      test('throws NetworkException when the handshake fails', () async {
        when(() => channel.ready)
            .thenAnswer((_) => Future.error(const SocketException('refused')));
        await expectLater(
          client.connect('abc'),
          throwsA(
            isA<NetworkException>().having(
              (e) => e.error,
              'error',
              isA<SocketException>(),
            ),
          ),
        );
      });

      test('throws NetworkException when the channel cannot be created', () {
        client = TerminalSocketClient(
          baseUrl: Uri.parse('http://h'),
          channelFactory: (_) => throw const SocketException('bad'),
        );
        expect(client.connect('abc'), throwsA(isA<NetworkException>()));
      });

      test('uses a real WebSocket by default', () async {
        final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        final port = server.port;
        await server.close();
        client = TerminalSocketClient(
          baseUrl: Uri.parse('http://127.0.0.1:$port'),
        );
        await expectLater(
          client.connect('abc'),
          throwsA(isA<NetworkException>()),
        );
      });
    });

    group('with an api client', () {
      late TermoteApiClient apiClient;

      setUp(() {
        apiClient = _MockTermoteApiClient();
        client = TerminalSocketClient(
          baseUrl: Uri.parse('http://h'),
          channelFactory: (_) => channel,
          apiClient: apiClient,
        );
        when(() => channel.ready)
            .thenAnswer((_) => Future.error(const SocketException('refused')));
      });

      test(
        'connect throws UnauthorizedException when the session expired',
        () async {
          when(apiClient.me).thenThrow(const UnauthorizedException());
          await expectLater(
            client.connect('abc'),
            throwsA(isA<UnauthorizedException>()),
          );
          verify(apiClient.me).called(1);
        },
      );

      test(
        'connect throws NetworkException when the session is valid',
        () async {
          when(apiClient.me)
              .thenAnswer((_) async => const AuthUser(username: 'alice'));
          await expectLater(
            client.connect('abc'),
            throwsA(isA<NetworkException>()),
          );
        },
      );

      test(
        'checkSession assumes a valid session when it cannot tell',
        () async {
          when(apiClient.me).thenThrow(const NetworkException('offline'));
          expect(await client.checkSession(), isTrue);
        },
      );

      test('checkSession is true without an api client', () async {
        expect(await buildClient().checkSession(), isTrue);
      });
    });
  });
}
