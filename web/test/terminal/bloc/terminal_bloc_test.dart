import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:terminal_repository/terminal_repository.dart';
import 'package:termote/terminal/terminal.dart';

import '../../helpers/helpers.dart';

class _MockTerminalSession extends Mock implements TerminalSession;

/// A session whose output and end are driven by the test.
class _FakeSession {
  new() {
    when(() => session.output).thenAnswer((_) => output.stream);
    when(() => session.closed).thenAnswer((_) => closed.future);
    when(session.close).thenAnswer((_) async {
      const closure = TerminalClosure(
        reason: TerminalCloseReason.closedByClient,
      );
      end(closure);
      return closure;
    });
  }

  final session = _MockTerminalSession();
  final output = StreamController<Uint8List>();
  final closed = Completer<TerminalClosure>();

  void end(TerminalClosure closure) {
    if (closed.isCompleted) return;
    closed.complete(closure);
    unawaited(output.close());
  }
}

void main() {
  const containerId = 'a1';
  const connecting = TerminalState();
  final connected = isA<TerminalState>()
      .having((state) => state.status, 'status', TerminalStatus.connected)
      .having((state) => state.closeReason, 'closeReason', isNull)
      .having((state) => state.output, 'output', isNotNull);

  group('TerminalBloc', () {
    late TerminalRepository terminalRepository;
    late _FakeSession fake;

    setUp(() {
      terminalRepository = MockTerminalRepository();
      fake = _FakeSession();
      when(
        () => terminalRepository.openSession(
          any(),
          cols: any(named: 'cols'),
          rows: any(named: 'rows'),
        ),
      ).thenAnswer((_) async => fake.session);
    });

    TerminalBloc buildBloc() => TerminalBloc(
      terminalRepository: terminalRepository,
      containerId: containerId,
    );

    test('initial state is connecting', () {
      expect(buildBloc().state, equals(connecting));
    });

    group('TerminalConnectRequested', () {
      blocTest<TerminalBloc, TerminalState>(
        'opens a shell in the container',
        build: buildBloc,
        act: (bloc) => bloc.add(const TerminalConnectRequested()),
        expect: () => [connecting, connected],
        verify: (_) {
          verify(() => terminalRepository.openSession(containerId)).called(1);
        },
      );

      blocTest<TerminalBloc, TerminalState>(
        'opens the shell with the known terminal size',
        build: buildBloc,
        act: (bloc) => bloc
          ..add(const TerminalResized(cols: 80, rows: 24))
          ..add(const TerminalConnectRequested()),
        expect: () => [connecting, connected],
        verify: (_) {
          verify(
            () =>
                terminalRepository.openSession(containerId, cols: 80, rows: 24),
          ).called(1);
          verifyNever(() => fake.session.resize(any(), any()));
        },
      );

      blocTest<TerminalBloc, TerminalState>(
        'applies a resize that happened while the shell was opening',
        setUp: () {
          final opened = Completer<TerminalSession>();
          when(
            () => terminalRepository.openSession(
              any(),
              cols: any(named: 'cols'),
              rows: any(named: 'rows'),
            ),
          ).thenAnswer((_) => opened.future);
          Future<void>.delayed(Duration.zero, () {
            opened.complete(fake.session);
          });
        },
        build: buildBloc,
        act: (bloc) => bloc
          ..add(const TerminalConnectRequested())
          ..add(const TerminalResized(cols: 120, rows: 40)),
        wait: const Duration(milliseconds: 10),
        expect: () => [connecting, connected],
        verify: (_) {
          verify(() => fake.session.resize(120, 40)).called(1);
        },
      );

      blocTest<TerminalBloc, TerminalState>(
        'ignores a request while connecting',
        setUp: () {
          final opened = Completer<TerminalSession>();
          when(
            () => terminalRepository.openSession(
              any(),
              cols: any(named: 'cols'),
              rows: any(named: 'rows'),
            ),
          ).thenAnswer((_) => opened.future);
          Future<void>.delayed(Duration.zero, () {
            opened.complete(fake.session);
          });
        },
        build: buildBloc,
        act: (bloc) => bloc
          ..add(const TerminalConnectRequested())
          ..add(const TerminalConnectRequested()),
        wait: const Duration(milliseconds: 10),
        expect: () => [connecting, connected],
        verify: (_) {
          verify(() => terminalRepository.openSession(containerId)).called(1);
        },
      );

      blocTest<TerminalBloc, TerminalState>(
        'emits error when the shell cannot be opened',
        setUp: () {
          when(
            () => terminalRepository.openSession(
              any(),
              cols: any(named: 'cols'),
              rows: any(named: 'rows'),
            ),
          ).thenThrow(const TerminalConnectionFailure('refused'));
        },
        build: buildBloc,
        act: (bloc) => bloc.add(const TerminalConnectRequested()),
        expect: () => [
          connecting,
          const TerminalState(status: TerminalStatus.error),
        ],
        errors: () => [isA<TerminalConnectionFailure>()],
      );

      blocTest<TerminalBloc, TerminalState>(
        'closes the current shell and opens a new one',
        build: buildBloc,
        act: (bloc) async {
          bloc.add(const TerminalConnectRequested());
          await Future<void>.delayed(Duration.zero);
          final first = fake;
          fake = _FakeSession();
          bloc.add(const TerminalConnectRequested());
          await Future<void>.delayed(Duration.zero);
          verify(first.session.close).called(1);
        },
        expect: () => [connecting, connected, connecting, connected],
      );

      test('closes a shell opened after the bloc closed', () async {
        final opened = Completer<TerminalSession>();
        when(
          () => terminalRepository.openSession(
            any(),
            cols: any(named: 'cols'),
            rows: any(named: 'rows'),
          ),
        ).thenAnswer((_) => opened.future);
        final bloc = buildBloc()..add(const TerminalConnectRequested());
        await Future<void>.delayed(Duration.zero);
        await bloc.close();

        opened.complete(fake.session);
        await Future<void>.delayed(Duration.zero);

        verify(fake.session.close).called(1);
      });
    });

    group('output', () {
      test('carries the shell output decoded as UTF-8', () async {
        final bloc = buildBloc()..add(const TerminalConnectRequested());
        await Future<void>.delayed(Duration.zero);
        final output = <String>[];
        bloc.state.output!.listen(output.add);

        final bytes = utf8.encode('olá ✓');
        // A multi-byte character split across two chunks.
        fake.output
          ..add(Uint8List.fromList(bytes.sublist(0, 3)))
          ..add(Uint8List.fromList(bytes.sublist(3)));
        await Future<void>.delayed(Duration.zero);

        expect(output.join(), equals('olá ✓'));
        await bloc.close();
      });

      test('is kept once the shell ends, to deliver its last words', () async {
        final bloc = buildBloc()..add(const TerminalConnectRequested());
        await Future<void>.delayed(Duration.zero);
        final output = bloc.state.output;

        fake.output.add(Uint8List.fromList(utf8.encode('logout')));
        fake.end(
          const TerminalClosure(reason: TerminalCloseReason.sessionEnded),
        );
        await Future<void>.delayed(Duration.zero);

        expect(bloc.state.status, equals(TerminalStatus.disconnected));
        expect(bloc.state.output, same(output));
        expect(await output!.join(), equals('logout'));
        await bloc.close();
      });

      test('is replaced by a reconnect', () async {
        final bloc = buildBloc()..add(const TerminalConnectRequested());
        await Future<void>.delayed(Duration.zero);
        final first = bloc.state.output;
        fake = _FakeSession();
        bloc.add(const TerminalConnectRequested());
        await Future<void>.delayed(Duration.zero);

        expect(bloc.state.output, isNot(same(first)));
        await bloc.close();
      });
    });

    group('TerminalInputSent', () {
      blocTest<TerminalBloc, TerminalState>(
        'writes to the shell',
        build: buildBloc,
        act: (bloc) async {
          bloc.add(const TerminalConnectRequested());
          await Future<void>.delayed(Duration.zero);
          bloc.add(const TerminalInputSent('ls\r'));
        },
        verify: (_) {
          verify(() => fake.session.write('ls\r')).called(1);
        },
      );

      blocTest<TerminalBloc, TerminalState>(
        'is dropped without a shell',
        build: buildBloc,
        act: (bloc) => bloc.add(const TerminalInputSent('ls\r')),
        expect: () => <TerminalState>[],
        verify: (_) {
          verifyNever(() => fake.session.write(any()));
        },
      );
    });

    group('TerminalResized', () {
      blocTest<TerminalBloc, TerminalState>(
        'resizes the shell',
        build: buildBloc,
        act: (bloc) async {
          bloc.add(const TerminalConnectRequested());
          await Future<void>.delayed(Duration.zero);
          bloc.add(const TerminalResized(cols: 100, rows: 30));
        },
        verify: (_) {
          verify(() => fake.session.resize(100, 30)).called(1);
        },
      );
    });

    group('when the shell ends', () {
      for (final reason in TerminalCloseReason.values) {
        blocTest<TerminalBloc, TerminalState>(
          'emits disconnected with ${reason.name}',
          build: buildBloc,
          act: (bloc) async {
            bloc.add(const TerminalConnectRequested());
            await Future<void>.delayed(Duration.zero);
            fake.end(TerminalClosure(reason: reason, code: 1000));
          },
          expect: () => [
            connecting,
            connected,
            isA<TerminalState>()
                .having(
                  (state) => state.status,
                  'status',
                  TerminalStatus.disconnected,
                )
                .having((state) => state.closeReason, 'closeReason', reason),
          ],
        );
      }

      blocTest<TerminalBloc, TerminalState>(
        'drops input afterwards',
        build: buildBloc,
        act: (bloc) async {
          bloc.add(const TerminalConnectRequested());
          await Future<void>.delayed(Duration.zero);
          fake.end(
            const TerminalClosure(reason: TerminalCloseReason.sessionEnded),
          );
          await Future<void>.delayed(Duration.zero);
          bloc.add(const TerminalInputSent('ls\r'));
        },
        skip: 3,
        verify: (_) {
          verifyNever(() => fake.session.write(any()));
        },
      );

      test('is ignored once the bloc closed', () async {
        final bloc = buildBloc()..add(const TerminalConnectRequested());
        await Future<void>.delayed(Duration.zero);
        await bloc.close();
        await Future<void>.delayed(Duration.zero);

        expect(fake.closed.isCompleted, isTrue);
        expect(bloc.state, connected);
      });
    });

    test('close closes the shell', () async {
      final bloc = buildBloc()..add(const TerminalConnectRequested());
      await Future<void>.delayed(Duration.zero);

      await bloc.close();

      verify(fake.session.close).called(1);
    });
  });

  group('TerminalEvent', () {
    test('supports value equality', () {
      // Distinct instances, so equality goes through props.
      // ignore: prefer_const_constructors
      expect(TerminalConnectRequested(), equals(TerminalConnectRequested()));
      expect(
        const TerminalInputSent('a'),
        equals(const TerminalInputSent('a')),
      );
      expect(
        const TerminalInputSent('a'),
        isNot(equals(const TerminalInputSent('b'))),
      );
      expect(
        const TerminalResized(cols: 80, rows: 24),
        equals(const TerminalResized(cols: 80, rows: 24)),
      );
      expect(
        const TerminalResized(cols: 80, rows: 24),
        isNot(equals(const TerminalResized(cols: 80, rows: 25))),
      );
    });
  });
}
