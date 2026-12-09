import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:terminal_repository/terminal_repository.dart';
import 'package:termote/terminal/terminal.dart';
import 'package:xterm/xterm.dart' as xterm;

import '../../helpers/helpers.dart';

void main() {
  setUpAll(() {
    registerFallbackValue(const TerminalConnectRequested());
  });

  group('TerminalPage', () {
    late TerminalRepository terminalRepository;
    late SharedPreferencesAsync preferences;

    setUp(() {
      terminalRepository = MockTerminalRepository();
      preferences = MockSharedPreferencesAsync();
      when(
        () => terminalRepository.openSession(
          any(),
          cols: any(named: 'cols'),
          rows: any(named: 'rows'),
        ),
      ).thenAnswer((_) => Completer<TerminalSession>().future);
      when(() => preferences.getBool(any())).thenAnswer((_) async => null);
    });

    testWidgets('connects to the container and shows its name', (tester) async {
      await tester.pumpApp(
        const TerminalPage(containerId: 'abc123', containerName: 'alpha'),
        terminalRepository: terminalRepository,
        preferences: preferences,
      );

      expect(find.text('Terminal: alpha'), findsOneWidget);
      verify(
        () => terminalRepository.openSession(
          'abc123',
          cols: any(named: 'cols'),
          rows: any(named: 'rows'),
        ),
      ).called(1);
      verify(() => preferences.getBool(TerminalSettingsCubit.optionAsMetaKey))
          .called(1);
    });

    testWidgets('shows the container id when the name is unknown', (
      tester,
    ) async {
      await tester.pumpApp(
        const TerminalPage(containerId: 'abc123'),
        terminalRepository: terminalRepository,
        preferences: preferences,
      );

      expect(find.text('Terminal: abc123'), findsOneWidget);
    });

    test('location builds the terminal path', () {
      expect(
        TerminalPage.location('abc123'),
        equals('/containers/abc123/terminal'),
      );
      expect(
        TerminalPage.location('a/b', name: 'my box'),
        equals('/containers/a%2Fb/terminal?name=my+box'),
      );
    });
  });

  group('TerminalPageView', () {
    late TerminalBloc terminalBloc;
    late TerminalSettingsCubit settingsCubit;
    late MockGoRouter goRouter;

    setUp(() {
      terminalBloc = MockTerminalBloc();
      settingsCubit = MockTerminalSettingsCubit();
      goRouter = MockGoRouter();
      when(() => terminalBloc.state)
          .thenReturn(const TerminalState(status: TerminalStatus.connected));
      when(() => settingsCubit.state).thenReturn(const TerminalSettingsState());
      when(() => settingsCubit.setOptionAsMeta(enabled: any(named: 'enabled')))
          .thenAnswer((_) async {});
    });

    tearDown(() => debugDefaultTargetPlatformOverride = null);

    Future<void> pumpView(WidgetTester tester) => tester.pumpApp(
      MultiBlocProvider(
        providers: [
          BlocProvider.value(value: terminalBloc),
          BlocProvider.value(value: settingsCubit),
        ],
        child: const TerminalPageView(title: 'alpha'),
      ),
      goRouter: goRouter,
    );

    Finder reconnectIconButton() =>
        find.byKey(const Key('terminalPageView_reconnect_iconButton'));

    Finder bannerButton() =>
        find.byKey(const Key('terminalStatusBanner_reconnect_button'));

    FocusNode terminalFocus(WidgetTester tester) =>
        tester.widget<TerminalScreen>(find.byType(TerminalScreen)).focusNode!;

    testWidgets('shows progress while connecting', (tester) async {
      when(() => terminalBloc.state).thenReturn(const TerminalState());
      await pumpView(tester);

      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(
        tester.widget<IconButton>(reconnectIconButton()).onPressed,
        isNull,
      );
      expect(find.byType(MaterialBanner), findsNothing);
    });

    testWidgets('reconnects from the app bar', (tester) async {
      await pumpView(tester);

      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.byType(MaterialBanner), findsNothing);
      await tester.tap(reconnectIconButton());

      verify(() => terminalBloc.add(const TerminalConnectRequested()))
          .called(1);
    });

    testWidgets('goes back home', (tester) async {
      await pumpView(tester);

      await tester.tap(
        find.byKey(const Key('terminalPageView_back_iconButton')),
      );

      verify(() => goRouter.go('/')).called(1);
    });

    final messages = {
      const TerminalState(
        status: TerminalStatus.disconnected,
        closeReason: TerminalCloseReason.sessionEnded,
      ): 'The session ended.',
      const TerminalState(
        status: TerminalStatus.disconnected,
        closeReason: TerminalCloseReason.closedByClient,
      ): 'The session ended.',
      const TerminalState(
        status: TerminalStatus.disconnected,
        closeReason: TerminalCloseReason.connectionLost,
      ): 'The connection to the container was lost.',
      const TerminalState(status: TerminalStatus.error):
          'Could not open a terminal. Check that the container is running.',
    };
    for (final MapEntry(key: state, value: message) in messages.entries) {
      testWidgets('tells why there is no shell: $state', (tester) async {
        when(() => terminalBloc.state).thenReturn(state);
        await pumpView(tester);

        expect(find.text(message), findsOneWidget);
        await tester.tap(bannerButton());

        verify(() => terminalBloc.add(const TerminalConnectRequested()))
            .called(1);
      });
    }

    testWidgets('sends the input to the shell', (tester) async {
      await pumpView(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);

      verify(() => terminalBloc.add(const TerminalInputSent('\r'))).called(1);
    });

    testWidgets('renders the shell output', (tester) async {
      when(() => terminalBloc.state).thenReturn(
        TerminalState(
          status: TerminalStatus.connected,
          output: Stream.value('hello'),
        ),
      );
      await pumpView(tester);
      await tester.pump();

      final terminal = tester
          .widget<xterm.TerminalView>(find.byType(xterm.TerminalView))
          .terminal;
      expect(terminal.buffer.lines.toList().join(), contains('hello'));
    });

    testWidgets('reports the terminal size', (tester) async {
      await pumpView(tester);

      verify(() => terminalBloc.add(any(that: isA<TerminalResized>())))
          .called(greaterThanOrEqualTo(1));
    });

    testWidgets('focuses the terminal on load', (tester) async {
      await pumpView(tester);

      expect(terminalFocus(tester).hasFocus, isTrue);
    });

    testWidgets('focuses the terminal again once connected', (tester) async {
      final states = StreamController<TerminalState>();
      addTearDown(states.close);
      when(() => terminalBloc.state).thenReturn(const TerminalState());
      whenListen(
        terminalBloc,
        states.stream,
        initialState: const TerminalState(),
      );
      await pumpView(tester);
      terminalFocus(tester).unfocus();
      await tester.pump();
      expect(terminalFocus(tester).hasFocus, isFalse);

      states.add(const TerminalState(status: TerminalStatus.connected));
      await tester.pump();

      expect(terminalFocus(tester).hasFocus, isTrue);
    });

    testWidgets('has no settings menu outside macOS', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      await pumpView(tester);

      expect(find.byType(TerminalMenuButton), findsNothing);
      debugDefaultTargetPlatformOverride = null;
    });

    group('on macOS', () {
      Finder menuButton() =>
          find.byKey(const Key('terminalMenuButton_popupMenuButton'));

      Finder optionAsMetaItem() =>
          find.byKey(const Key('terminalMenuButton_optionAsMeta_menuItem'));

      testWidgets('turns Option as Meta on', (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
        await pumpView(tester);

        await tester.tap(menuButton());
        await tester.pumpAndSettle();
        expect(
          tester.widget<CheckedPopupMenuItem<bool>>(optionAsMetaItem()).checked,
          isFalse,
        );
        await tester.tap(optionAsMetaItem());
        await tester.pumpAndSettle();

        verify(() => settingsCubit.setOptionAsMeta(enabled: true)).called(1);
        expect(terminalFocus(tester).hasFocus, isTrue);
        debugDefaultTargetPlatformOverride = null;
      });

      testWidgets('turns Option as Meta off', (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
        when(() => settingsCubit.state)
            .thenReturn(const TerminalSettingsState(optionAsMeta: true));
        await pumpView(tester);

        await tester.tap(menuButton());
        await tester.pumpAndSettle();
        await tester.tap(optionAsMetaItem());
        await tester.pumpAndSettle();

        verify(() => settingsCubit.setOptionAsMeta(enabled: false)).called(1);
        debugDefaultTargetPlatformOverride = null;
      });

      testWidgets('focuses the terminal when the menu is dismissed', (
        tester,
      ) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
        await pumpView(tester);

        await tester.tap(menuButton());
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();

        expect(terminalFocus(tester).hasFocus, isTrue);
        verifyNever(
          () => settingsCubit.setOptionAsMeta(enabled: any(named: 'enabled')),
        );
        debugDefaultTargetPlatformOverride = null;
      });
    });
  });
}
