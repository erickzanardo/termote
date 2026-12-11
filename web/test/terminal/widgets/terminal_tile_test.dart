import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:terminal_repository/terminal_repository.dart';
import 'package:termote/terminal/terminal.dart';

import '../../helpers/helpers.dart';

void main() {
  setUpAll(() {
    registerFallbackValue(const TerminalConnectRequested());
  });

  group('TerminalTile', () {
    late TerminalBloc terminalBloc;
    late TerminalSettingsCubit settingsCubit;
    late TileLayoutCubit layoutCubit;
    late FocusNode focusNode;

    setUp(() {
      terminalBloc = MockTerminalBloc();
      settingsCubit = MockTerminalSettingsCubit();
      layoutCubit = MockTileLayoutCubit();
      focusNode = FocusNode();
      when(() => terminalBloc.state)
          .thenReturn(const TerminalState(status: TerminalStatus.connected));
      when(() => settingsCubit.state).thenReturn(const TerminalSettingsState());
      when(() => layoutCubit.state)
          .thenReturn(const TileLayoutState(layout: TileLeaf(7), focusedId: 7));
    });

    tearDown(() => focusNode.dispose());

    Future<void> pumpTile(
      WidgetTester tester, {
      bool focused = true,
      bool showFocus = false,
    }) => tester.pumpApp(
      MultiBlocProvider(
        providers: [
          BlocProvider.value(value: terminalBloc),
          BlocProvider.value(value: settingsCubit),
          BlocProvider.value(value: layoutCubit),
        ],
        child: Scaffold(
          body: TerminalTile(
            id: 7,
            focusNode: focusNode,
            focused: focused,
            showFocus: showFocus,
          ),
        ),
      ),
    );

    Finder retryButton() =>
        find.byKey(const Key('terminalTileBanner_retry_button'));

    BoxDecoration decorationOf(WidgetTester tester) =>
        tester
                .widget<DecoratedBox>(
                  find
                      .descendant(
                        of: find.byType(TerminalTile),
                        matching: find.byType(DecoratedBox),
                      )
                      .first,
                )
                .decoration
            as BoxDecoration;

    testWidgets('shows progress while connecting', (tester) async {
      when(() => terminalBloc.state).thenReturn(const TerminalState());
      await pumpTile(tester);

      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(retryButton(), findsNothing);
    });

    testWidgets('sends the input to its shell', (tester) async {
      await pumpTile(tester);
      focusNode.requestFocus();
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);

      verify(() => terminalBloc.add(const TerminalInputSent('\r'))).called(1);
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });

    testWidgets('reports its size', (tester) async {
      await pumpTile(tester);

      verify(() => terminalBloc.add(any(that: isA<TerminalResized>())))
          .called(greaterThanOrEqualTo(1));
    });

    testWidgets('focuses itself when clicked', (tester) async {
      await pumpTile(tester, focused: false);

      await tester.tap(find.byType(TerminalScreen));
      // Lets xterm.dart's double-tap timer run out.
      await tester.pump(const Duration(milliseconds: 300));

      verify(() => layoutCubit.focus(7)).called(1);
    });

    testWidgets('highlights the focused tile', (tester) async {
      await pumpTile(tester, showFocus: true);

      expect(decorationOf(tester).border, isNotNull);
      expect(decorationOf(tester).color, isNull);
    });

    testWidgets('dims the other tiles', (tester) async {
      await pumpTile(tester, focused: false, showFocus: true);

      expect(decorationOf(tester).border, isNull);
      expect(decorationOf(tester).color, isNotNull);
    });

    testWidgets('is plain when it is the only tile', (tester) async {
      await pumpTile(tester);

      expect(decorationOf(tester), const BoxDecoration());
    });

    final exits = {
      TerminalCloseReason.sessionEnded: true,
      TerminalCloseReason.closedByClient: true,
      TerminalCloseReason.connectionLost: false,
    };
    for (final MapEntry(key: reason, value: closes) in exits.entries) {
      testWidgets('${closes ? 'closes' : 'stays'} when the shell ends: '
          '$reason', (tester) async {
        final states = StreamController<TerminalState>();
        addTearDown(states.close);
        whenListen(
          terminalBloc,
          states.stream,
          initialState: const TerminalState(status: TerminalStatus.connected),
        );
        await pumpTile(tester);

        final state = TerminalState(
          status: TerminalStatus.disconnected,
          closeReason: reason,
        );
        when(() => terminalBloc.state).thenReturn(state);
        states.add(state);
        await tester.pump();

        if (closes) {
          verify(() => layoutCubit.closeTile(7)).called(1);
        } else {
          verifyNever(() => layoutCubit.closeTile(any()));
        }
      });
    }

    final messages = {
      const TerminalState(
        status: TerminalStatus.disconnected,
        closeReason: TerminalCloseReason.connectionLost,
      ): 'The connection to the container was lost.',
      const TerminalState(status: TerminalStatus.error):
          'Could not open a terminal. Check that the container is running.',
    };
    for (final MapEntry(key: state, value: message) in messages.entries) {
      testWidgets('offers a retry: $state', (tester) async {
        when(() => terminalBloc.state).thenReturn(state);
        await pumpTile(tester);

        expect(find.text(message), findsOneWidget);
        await tester.tap(retryButton());

        verify(() => terminalBloc.add(const TerminalConnectRequested()))
            .called(1);
      });
    }

    for (final focused in [true, false]) {
      testWidgets('${focused ? 'takes' : 'leaves'} the keyboard focus once '
          'connected when ${focused ? '' : 'not '}focused', (tester) async {
        final states = StreamController<TerminalState>();
        addTearDown(states.close);
        when(() => terminalBloc.state).thenReturn(const TerminalState());
        whenListen(
          terminalBloc,
          states.stream,
          initialState: const TerminalState(),
        );
        await pumpTile(tester, focused: focused);
        expect(focusNode.hasFocus, isFalse);

        states.add(const TerminalState(status: TerminalStatus.connected));
        await tester.pump();

        expect(focusNode.hasFocus, focused);
      });
    }
  });
}
