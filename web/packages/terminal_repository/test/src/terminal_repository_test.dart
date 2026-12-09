import 'package:mocktail/mocktail.dart';
import 'package:terminal_repository/terminal_repository.dart';
import 'package:termote_api_client/termote_api_client.dart';
import 'package:test/test.dart';

import '../helpers/fake_web_socket_channel.dart';

class _MockTerminalSocketClient extends Mock implements TerminalSocketClient;

void main() {
  group(TerminalRepository, () {
    late TerminalSocketClient client;
    late TerminalRepository repository;

    setUp(() {
      client = _MockTerminalSocketClient();
      when(() => client.checkSession()).thenAnswer((_) async => true);
      repository = TerminalRepository(client: client);
    });

    group('openSession', () {
      test('connects to the container with the initial size', () async {
        final channel = FakeWebSocketChannel();
        when(() => client.connect('abc', cols: 80, rows: 24))
            .thenAnswer((_) async => channel);

        final session = await repository.openSession('abc', cols: 80, rows: 24);

        expect(session, isA<TerminalSession>());
        expect(channel.hasListener, isTrue);
        verify(() => client.connect('abc', cols: 80, rows: 24)).called(1);
      });

      test('throws TerminalConnectionFailure when connecting fails', () {
        const error = NetworkException('refused');
        when(() => client.connect('abc')).thenThrow(error);

        expect(
          repository.openSession('abc'),
          throwsA(
            isA<TerminalConnectionFailure>().having(
              (f) => f.error,
              'error',
              error,
            ),
          ),
        );
      });

      test('checks the session when the connection drops', () async {
        final channel = FakeWebSocketChannel();
        when(() => client.connect('abc')).thenAnswer((_) async => channel);

        final session = await repository.openSession('abc');
        await channel.serverClose(1006);
        await session.closed;
        await Future<void>.delayed(Duration.zero);

        verify(() => client.checkSession()).called(1);
      });

      test('does not check the session when the shell ends', () async {
        final channel = FakeWebSocketChannel();
        when(() => client.connect('abc')).thenAnswer((_) async => channel);

        final session = await repository.openSession('abc');
        await channel.serverClose(1000);
        await session.closed;
        await Future<void>.delayed(Duration.zero);

        verifyNever(() => client.checkSession());
      });
    });
  });
}
