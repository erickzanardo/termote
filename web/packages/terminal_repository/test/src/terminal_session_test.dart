import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:terminal_repository/terminal_repository.dart';
import 'package:test/test.dart';

import '../helpers/fake_web_socket_channel.dart';

void main() {
  group(TerminalSession, () {
    late FakeWebSocketChannel channel;
    late TerminalSession session;

    setUp(() {
      channel = FakeWebSocketChannel();
      session = TerminalSession(channel);
    });

    group('output', () {
      test('emits binary frames as bytes', () async {
        final events = <Uint8List>[];
        session.output.listen(events.add);

        channel
          ..serverSend(Uint8List.fromList([104, 105]))
          ..serverSend([10]);
        await pumpEventQueue();

        expect(events, [
          Uint8List.fromList([104, 105]),
          Uint8List.fromList([10]),
        ]);
        expect(events.last, isA<Uint8List>());
      });

      test('ignores text frames', () async {
        final events = <Uint8List>[];
        session.output.listen(events.add);

        channel.serverSend('{"type":"something"}');
        await pumpEventQueue();

        expect(events, isEmpty);
      });

      test('buffers output until listened to', () async {
        channel.serverSend(Uint8List.fromList([36, 32]));
        await pumpEventQueue();

        expect(await session.output.first, Uint8List.fromList([36, 32]));
      });

      test('pauses the socket while the listener is paused', () async {
        final subscription = session.output.listen((_) {})..pause();
        await pumpEventQueue();
        expect(channel.isPaused, isTrue);

        subscription.resume();
        await pumpEventQueue();
        expect(channel.isPaused, isFalse);
        await subscription.cancel();
      });

      test('ends when the session closes', () async {
        final done = expectLater(session.output, emitsDone);
        await channel.serverClose(1000);
        await done;
      });
    });

    group('write', () {
      test('sends bytes as a binary frame', () {
        session.write(Uint8List.fromList([3]));
        expect(channel.sent, [
          Uint8List.fromList([3]),
        ]);
      });

      test('sends a List<int> as a binary frame', () {
        session.write([4, 5]);
        expect(channel.sent.single, isA<Uint8List>());
        expect(channel.sent.single, [4, 5]);
      });

      test('sends a String UTF-8 encoded as a binary frame', () {
        session.write('ls é\n');
        expect(channel.sent.single, isA<Uint8List>());
        expect(channel.sent.single, utf8.encode('ls é\n'));
      });

      test('throws an ArgumentError for other types', () {
        expect(() => session.write(42), throwsArgumentError);
        expect(channel.sent, isEmpty);
      });

      test('does nothing once closed', () async {
        await session.close();
        session.write('ls');
        expect(channel.sent, isEmpty);
      });
    });

    group('resize', () {
      test('sends a JSON text frame', () {
        session.resize(120, 40);
        final frame = channel.sent.single;
        expect(frame, isA<String>());
        expect(jsonDecode(frame! as String), {
          'type': 'resize',
          'cols': 120,
          'rows': 40,
        });
      });

      test('does nothing once closed', () async {
        await channel.serverClose(1000);
        await pumpEventQueue();
        session.resize(120, 40);
        expect(channel.sent, isEmpty);
      });
    });

    group('close', () {
      test('closes the socket normally and reports closedByClient', () async {
        expect(session.isClosed, isFalse);

        final closure = await session.close();

        expect(channel.sinkClosed, isTrue);
        expect(channel.sinkCloseCode, 1000);
        expect(
          closure,
          const TerminalClosure(
            reason: TerminalCloseReason.closedByClient,
            code: 1000,
          ),
        );
        expect(await session.closed, closure);
        expect(session.isClosed, isTrue);
      });

      test('is closed as soon as closing starts', () {
        unawaited(session.close());
        expect(session.isClosed, isTrue);
      });

      test('can be called more than once', () async {
        final first = await session.close();
        expect(await session.close(), first);
      });

      test('returns the closure when the server closed first', () async {
        await channel.serverClose(1000, 'exit');
        expect(
          await session.close(),
          const TerminalClosure(
            reason: TerminalCloseReason.sessionEnded,
            code: 1000,
            message: 'exit',
          ),
        );
        expect(channel.sinkClosed, isFalse);
      });
    });

    group('closed', () {
      test('reports sessionEnded on a normal close by the server', () async {
        await channel.serverClose(1000, 'shell exited');
        expect(
          await session.closed,
          const TerminalClosure(
            reason: TerminalCloseReason.sessionEnded,
            code: 1000,
            message: 'shell exited',
          ),
        );
        expect(session.isClosed, isTrue);
      });

      test('reports connectionLost on an abnormal close', () async {
        await channel.serverClose(1011, 'internal error');
        expect(
          await session.closed,
          const TerminalClosure(
            reason: TerminalCloseReason.connectionLost,
            code: 1011,
            message: 'internal error',
          ),
        );
      });

      test('reports connectionLost when the socket drops', () async {
        await channel.serverClose();
        expect(
          await session.closed,
          const TerminalClosure(reason: TerminalCloseReason.connectionLost),
        );
      });

      test('reports connectionLost on a socket error', () async {
        final done = expectLater(session.output, emitsDone);
        channel.serverError(Exception('reset'));
        expect(
          await session.closed,
          const TerminalClosure(reason: TerminalCloseReason.connectionLost),
        );
        await done;
      });
    });
  });
}
