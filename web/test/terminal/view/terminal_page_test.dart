import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:terminal_repository/terminal_repository.dart';
import 'package:termote/terminal/terminal.dart';
import 'package:xterm/xterm.dart' as xterm;

import '../../helpers/helpers.dart';

class _MockTerminalSession extends Mock implements TerminalSession;

/// A shell whose end is driven by the test.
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

  /// The shell exits, e.g. after `exit`.
  void exit() =>
      end(const TerminalClosure(reason: TerminalCloseReason.sessionEnded));
}

void main() {
  const platforms = TargetPlatformVariant({
    TargetPlatform.macOS,
    TargetPlatform.linux,
  });

  group('TerminalPage', () {
    late TerminalRepository terminalRepository;
    late SharedPreferencesAsync preferences;
    late MockGoRouter goRouter;
    late MockBeforeUnloadPrompt beforeUnloadPrompt;
    late TerminalLeaveGuard leaveGuard;
    late List<_FakeSession> sessions;

    setUp(() {
      terminalRepository = MockTerminalRepository();
      preferences = MockSharedPreferencesAsync();
      goRouter = MockGoRouter();
      beforeUnloadPrompt = MockBeforeUnloadPrompt();
      leaveGuard = TerminalLeaveGuard(beforeUnloadPrompt: beforeUnloadPrompt);
      sessions = [];
      when(
        () => terminalRepository.openSession(
          any(),
          cols: any(named: 'cols'),
          rows: any(named: 'rows'),
        ),
      ).thenAnswer((_) async {
        final fake = _FakeSession();
        sessions.add(fake);
        return fake.session;
      });
      when(() => preferences.getString(any())).thenAnswer((_) async => null);
      when(() => preferences.getBool(any())).thenAnswer((_) async => null);
      when(() => preferences.setString(any(), any())).thenAnswer((_) async {});
    });

    Future<void> pumpPage(WidgetTester tester, {String? name = 'alpha'}) async {
      await tester.pumpApp(
        TerminalPage(
          containerId: 'abc123',
          containerName: name,
          leaveGuard: leaveGuard,
        ),
        terminalRepository: terminalRepository,
        preferences: preferences,
        goRouter: goRouter,
      );
      await tester.pump();
    }

    void verifyOpened(int times) => verify(
      () => terminalRepository.openSession(
        'abc123',
        cols: any(named: 'cols'),
        rows: any(named: 'rows'),
      ),
    ).called(times);

    List<TerminalTile> tiles(WidgetTester tester) =>
        tester.widgetList<TerminalTile>(find.byType(TerminalTile)).toList();

    xterm.Terminal terminalOf(WidgetTester tester, int index) => tester
        .widget<xterm.TerminalView>(find.byType(xterm.TerminalView).at(index))
        .terminal;

    /// Presses the tiling shortcut with [key] on the current platform.
    Future<void> pressShortcut(
      WidgetTester tester,
      LogicalKeyboardKey key,
    ) async {
      final modifier = defaultTargetPlatform == TargetPlatform.macOS
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.altLeft;
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(modifier);
      await tester.pump();
    }

    Finder reconnectIconButton() =>
        find.byKey(const Key('terminalPageView_reconnect_iconButton'));

    Finder menuButton() =>
        find.byKey(const Key('terminalMenuButton_popupMenuButton'));

    testWidgets('opens a single tile and shows the container name', (
      tester,
    ) async {
      await pumpPage(tester);

      expect(find.text('Terminal: alpha'), findsOneWidget);
      expect(tiles(tester), hasLength(1));
      verifyOpened(1);
      verify(
        () => preferences.getString(TerminalSettingsCubit.optionKeyModeKey),
      ).called(1);
    });

    testWidgets('shows the container id when the name is unknown', (
      tester,
    ) async {
      await pumpPage(tester, name: null);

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

    group('back arrow', () {
      Finder backButton() =>
          find.byKey(const Key('terminalPageView_back_iconButton'));

      testWidgets('goes back home once the user leaves', (tester) async {
        await pumpPage(tester);

        await tester.tap(backButton());
        await tester.pumpAndSettle();
        expect(find.byType(LeaveTerminalDialog), findsOneWidget);
        verifyNever(() => goRouter.go(any()));

        await tester.tap(
          find.byKey(const Key('leaveTerminalDialog_leave_button')),
        );
        await tester.pumpAndSettle();

        verify(() => goRouter.go('/')).called(1);
        // The route's onExit does not ask again.
        expect(
          leaveGuard.confirmLeave(tester.element(backButton())),
          isA<SynchronousFuture<bool>>(),
        );
      });

      testWidgets('keeps the shell when the user stays', (tester) async {
        await pumpPage(tester);

        await tester.tap(backButton());
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('leaveTerminalDialog_stay_button')),
        );
        await tester.pumpAndSettle();

        verifyNever(() => goRouter.go(any()));
        verifyNever(sessions.single.session.close);
        expect(tiles(tester), hasLength(1));
        expect(leaveGuard.hasConnectedShell, isTrue);
      });

      testWidgets('goes back home without asking once the shell exited', (
        tester,
      ) async {
        await pumpPage(tester);
        sessions[0].exit();
        await tester.pump();
        await tester.pump();

        await tester.tap(backButton());
        await tester.pumpAndSettle();

        expect(find.byType(LeaveTerminalDialog), findsNothing);
        verify(() => goRouter.go('/')).called(1);
      });

      testWidgets('goes back home without asking while connecting', (
        tester,
      ) async {
        when(
          () => terminalRepository.openSession(
            any(),
            cols: any(named: 'cols'),
            rows: any(named: 'rows'),
          ),
        ).thenAnswer((_) => Completer<TerminalSession>().future);
        await pumpPage(tester);

        await tester.tap(backButton());
        await tester.pump();

        expect(find.byType(LeaveTerminalDialog), findsNothing);
        verify(() => goRouter.go('/')).called(1);
      });
    });

    group('leave guard', () {
      testWidgets('reports a connected shell', (tester) async {
        await pumpPage(tester);

        expect(leaveGuard.hasConnectedShell, isTrue);
        verify(beforeUnloadPrompt.enable).called(1);
      });

      testWidgets('reports no shell once the last one exits', (tester) async {
        await pumpPage(tester);
        sessions[0].exit();
        await tester.pump();
        await tester.pump();

        expect(leaveGuard.hasConnectedShell, isFalse);
        verify(beforeUnloadPrompt.disable).called(greaterThan(0));
      });

      testWidgets('keeps reporting a shell while another tile has one', (
        tester,
      ) async {
        await pumpPage(tester);
        await pressShortcut(tester, LogicalKeyboardKey.keyV);
        await tester.pump();

        sessions[1].exit();
        await tester.pump();
        await tester.pump();

        expect(tiles(tester), hasLength(1));
        expect(leaveGuard.hasConnectedShell, isTrue);
      });

      testWidgets('reports no shell when the connection drops', (tester) async {
        await pumpPage(tester);

        sessions[0].end(
          const TerminalClosure(reason: TerminalCloseReason.connectionLost),
        );
        await tester.pump();
        await tester.pump();

        expect(tiles(tester), hasLength(1));
        expect(leaveGuard.hasConnectedShell, isFalse);
      });

      testWidgets('reports no shell once disposed', (tester) async {
        await pumpPage(tester);

        await tester.pumpWidget(const SizedBox());

        expect(leaveGuard.hasConnectedShell, isFalse);
        verify(beforeUnloadPrompt.disable).called(greaterThan(0));
      });
    });

    testWidgets('focuses the terminal on load', (tester) async {
      await pumpPage(tester);

      expect(tiles(tester).single.focusNode.hasFocus, isTrue);
      expect(tiles(tester).single.focused, isTrue);
      expect(tiles(tester).single.showFocus, isFalse);
    });

    testWidgets('splits side by side, keeping the first shell and its screen', (
      tester,
    ) async {
      await pumpPage(tester);
      final terminal = terminalOf(tester, 0);
      sessions.first.output.add(Uint8List.fromList('hello'.codeUnits));
      await tester.pump();

      await pressShortcut(tester, LogicalKeyboardKey.keyV);

      expect(tiles(tester), hasLength(2));
      verifyOpened(2);
      verifyNever(sessions.first.session.close);
      expect(identical(terminalOf(tester, 0), terminal), isTrue);
      expect(terminal.buffer.lines.toList().join(), contains('hello'));
      final first = tester.getRect(find.byType(TerminalTile).at(0));
      final second = tester.getRect(find.byType(TerminalTile).at(1));
      expect(second.left, closeTo(first.right, 0.01));
      expect(second.top, first.top);
      // The keys never reach a shell.
      verifyNever(() => sessions.first.session.write(any()));
    }, variant: platforms);

    testWidgets('splits stacked', (tester) async {
      await pumpPage(tester);

      await pressShortcut(tester, LogicalKeyboardKey.keyS);

      expect(tiles(tester), hasLength(2));
      final first = tester.getRect(find.byType(TerminalTile).at(0));
      final second = tester.getRect(find.byType(TerminalTile).at(1));
      expect(second.top, closeTo(first.bottom, 0.01));
      expect(second.left, first.left);
    }, variant: platforms);

    testWidgets('gives the keyboard focus to the new tile', (tester) async {
      await pumpPage(tester);

      await pressShortcut(tester, LogicalKeyboardKey.keyV);
      await tester.pump();

      expect(tiles(tester)[0].focusNode.hasFocus, isFalse);
      expect(tiles(tester)[1].focusNode.hasFocus, isTrue);
      expect(tiles(tester)[1].focused, isTrue);
      expect(tiles(tester).every((tile) => tile.showFocus), isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);

      verify(() => sessions[1].session.write('\r')).called(1);
      verifyNever(() => sessions[0].session.write(any()));
    });

    testWidgets('moves the focus with the keyboard', (tester) async {
      await pumpPage(tester);
      await pressShortcut(tester, LogicalKeyboardKey.keyV);
      await pressShortcut(tester, LogicalKeyboardKey.keyS);
      await tester.pump();
      // Left, top right, bottom right.
      expect(tiles(tester)[2].focusNode.hasFocus, isTrue);

      await pressShortcut(tester, LogicalKeyboardKey.keyK);
      expect(tiles(tester)[1].focusNode.hasFocus, isTrue);

      await pressShortcut(tester, LogicalKeyboardKey.keyH);
      expect(tiles(tester)[0].focusNode.hasFocus, isTrue);

      await pressShortcut(tester, LogicalKeyboardKey.keyL);
      expect(tiles(tester)[1].focusNode.hasFocus, isTrue);

      await pressShortcut(tester, LogicalKeyboardKey.keyJ);
      expect(tiles(tester)[2].focusNode.hasFocus, isTrue);

      verifyOpened(3);
      for (final session in sessions) {
        verifyNever(() => session.session.write(any()));
      }
    }, variant: platforms);

    testWidgets('focuses a tile when clicked', (tester) async {
      await pumpPage(tester);
      await pressShortcut(tester, LogicalKeyboardKey.keyV);

      await tester.tap(find.byType(TerminalScreen).at(0));
      // Lets xterm.dart's double-tap timer run out.
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();

      expect(tiles(tester)[0].focused, isTrue);
      expect(tiles(tester)[0].focusNode.hasFocus, isTrue);
    });

    testWidgets('resizes both shells on a split', (tester) async {
      await pumpPage(tester);
      final before =
          verify(() => sessions[0].session.resize(captureAny(), captureAny()))
                  .captured
                  .first
              as int;

      await pressShortcut(tester, LogicalKeyboardKey.keyV);
      await tester.pump();

      final after =
          verify(() => sessions[0].session.resize(captureAny(), captureAny()))
                  .captured[0]
              as int;
      expect(after, lessThan(before));
      verify(() => sessions[1].session.resize(any(), any())).called(1);
    });

    testWidgets('resizes every shell with the window', (tester) async {
      addTearDown(tester.view.reset);
      await pumpPage(tester);
      await pressShortcut(tester, LogicalKeyboardKey.keyS);
      await tester.pump();
      for (final session in sessions) {
        clearInteractions(session.session);
      }

      tester.view.physicalSize = tester.view.physicalSize * 1.5;
      await tester.pump();

      for (final session in sessions) {
        verify(() => session.session.resize(any(), any())).called(1);
      }
    });

    testWidgets('refuses a split that leaves a tile too small', (tester) async {
      await pumpPage(tester);

      for (var i = 0; i < 4; i++) {
        await pressShortcut(tester, LogicalKeyboardKey.keyV);
      }

      final cell = terminalCellSize(TextScaler.noScaling);
      final count = tiles(tester).length;
      expect(count, lessThan(5));
      for (final tile in find.byType(TerminalTile).evaluate()) {
        expect(
          tile.size!.width,
          greaterThanOrEqualTo(minTileColumns * cell.width),
        );
      }
      expect(
        find.text('There is no room to split this terminal.'),
        findsOneWidget,
      );
      verifyOpened(count);
    });

    testWidgets('refuses a stacked split that leaves a tile too short', (
      tester,
    ) async {
      await pumpPage(tester);

      for (var i = 0; i < 10; i++) {
        await pressShortcut(tester, LogicalKeyboardKey.keyS);
      }

      final cell = terminalCellSize(TextScaler.noScaling);
      expect(tiles(tester).length, lessThan(10));
      for (final tile in find.byType(TerminalTile).evaluate()) {
        expect(
          tile.size!.height,
          greaterThanOrEqualTo(minTileRows * cell.height),
        );
      }
      expect(
        find.text('There is no room to split this terminal.'),
        findsOneWidget,
      );
    });

    testWidgets('closes a tile whose shell exits', (tester) async {
      await pumpPage(tester);
      await pressShortcut(tester, LogicalKeyboardKey.keyV);

      sessions[1].exit();
      await tester.pump();
      await tester.pump();

      expect(tiles(tester), hasLength(1));
      expect(tiles(tester).single.focusNode.hasFocus, isTrue);
      expect(tiles(tester).single.showFocus, isFalse);
      verifyNever(sessions[0].session.close);
    });

    testWidgets('closes a tile that is not focused', (tester) async {
      await pumpPage(tester);
      await pressShortcut(tester, LogicalKeyboardKey.keyV);

      sessions[0].exit();
      await tester.pump();
      await tester.pump();

      expect(tiles(tester), hasLength(1));
      expect(tiles(tester).single.focusNode.hasFocus, isTrue);
    });

    testWidgets('starts over once the last shell exits', (tester) async {
      await pumpPage(tester);

      sessions[0].exit();
      await tester.pump();
      await tester.pump();

      expect(find.byType(TerminalTile), findsNothing);
      expect(find.text('The session ended.'), findsOneWidget);
      await tester.tap(
        find.byKey(const Key('terminalSessionEndedBanner_reconnect_button')),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('The session ended.'), findsNothing);
      expect(tiles(tester), hasLength(1));
      expect(tiles(tester).single.focusNode.hasFocus, isTrue);
      verifyOpened(2);
    });

    testWidgets('starts over from the app bar once the last shell exits', (
      tester,
    ) async {
      await pumpPage(tester);
      sessions[0].exit();
      await tester.pump();
      await tester.pump();

      await tester.tap(reconnectIconButton());
      await tester.pump();

      expect(tiles(tester), hasLength(1));
      verifyOpened(2);
    });

    testWidgets('keeps a tile whose shell failed to open, with a retry', (
      tester,
    ) async {
      var attempts = 0;
      when(
        () => terminalRepository.openSession(
          any(),
          cols: any(named: 'cols'),
          rows: any(named: 'rows'),
        ),
      ).thenAnswer((_) async {
        if (attempts++ == 0) throw const TerminalConnectionFailure('refused');
        final fake = _FakeSession();
        sessions.add(fake);
        return fake.session;
      });
      await pumpPage(tester);

      expect(tiles(tester), hasLength(1));
      await tester.tap(
        find.byKey(const Key('terminalTileBanner_retry_button')),
      );
      await tester.pump();

      expect(sessions, hasLength(1));
      expect(
        find.byKey(const Key('terminalTileBanner_retry_button')),
        findsNothing,
      );
    });

    testWidgets('reconnects the focused tile from the app bar', (tester) async {
      await pumpPage(tester);
      await pressShortcut(tester, LogicalKeyboardKey.keyV);

      await tester.tap(reconnectIconButton());
      await tester.pump();
      await tester.pump();

      verify(sessions[1].session.close).called(1);
      verifyNever(sessions[0].session.close);
      verifyOpened(3);
      expect(tiles(tester), hasLength(2));
      expect(tiles(tester)[1].focusNode.hasFocus, isTrue);
    });

    testWidgets('cannot reconnect while connecting', (tester) async {
      when(
        () => terminalRepository.openSession(
          any(),
          cols: any(named: 'cols'),
          rows: any(named: 'rows'),
        ),
      ).thenAnswer((_) => Completer<TerminalSession>().future);
      await pumpPage(tester);

      expect(
        tester.widget<IconButton>(reconnectIconButton()).onPressed,
        isNull,
      );
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    });

    testWidgets('closes every shell when left', (tester) async {
      await pumpPage(tester);
      await pressShortcut(tester, LogicalKeyboardKey.keyV);

      await tester.pumpWidget(const SizedBox());

      for (final session in sessions) {
        verify(session.session.close).called(1);
      }
    });

    testWidgets('lists the keyboard shortcuts', (tester) async {
      await pumpPage(tester);

      await tester.tap(menuButton());
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('terminalMenuButton_optionKey_header')),
        defaultTargetPlatform == TargetPlatform.macOS
            ? findsOneWidget
            : findsNothing,
      );
      await tester.tap(
        find.byKey(const Key('terminalMenuButton_keyboardShortcuts_menuItem')),
      );
      await tester.pumpAndSettle();

      final modifier = defaultTargetPlatform == TargetPlatform.macOS
          ? 'Cmd'
          : 'Alt';
      expect(find.text('Keyboard shortcuts'), findsOneWidget);
      for (final (label, key) in [
        ('Split side by side', 'V'),
        ('Split stacked', 'S'),
        ('Focus the terminal on the left', 'H'),
        ('Focus the terminal below', 'J'),
        ('Focus the terminal above', 'K'),
        ('Focus the terminal on the right', 'L'),
      ]) {
        expect(find.text(label), findsOneWidget);
        expect(find.text('$modifier+Shift+$key'), findsOneWidget);
      }

      await tester.tap(
        find.byKey(const Key('keyboardShortcutsDialog_close_button')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Keyboard shortcuts'), findsNothing);
      expect(tiles(tester).single.focusNode.hasFocus, isTrue);
    }, variant: platforms);

    testWidgets('focuses the terminal when the menu is dismissed', (
      tester,
    ) async {
      await pumpPage(tester);

      await tester.tap(menuButton());
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(tiles(tester).single.focusNode.hasFocus, isTrue);
    });

    group('on macOS', () {
      final macOS = TargetPlatformVariant.only(TargetPlatform.macOS);

      Finder optionKeyItem(OptionKeyMode mode) =>
          find.byKey(Key('terminalMenuButton_optionKey_${mode.name}_menuItem'));

      bool checked(WidgetTester tester, OptionKeyMode mode) => tester
          .widget<CheckedPopupMenuItem<Object>>(optionKeyItem(mode))
          .checked;

      testWidgets('picks what the Option keys do', (tester) async {
        await pumpPage(tester);

        await tester.tap(menuButton());
        await tester.pumpAndSettle();
        expect(find.text('Option key'), findsOneWidget);
        expect(checked(tester, OptionKeyMode.compose), isTrue);
        expect(checked(tester, OptionKeyMode.leftMeta), isFalse);
        expect(checked(tester, OptionKeyMode.bothMeta), isFalse);

        for (final (mode, label) in [
          (OptionKeyMode.leftMeta, 'Left Option is Meta'),
          (OptionKeyMode.bothMeta, 'Both Option keys are Meta'),
          (OptionKeyMode.compose, 'Option composes characters'),
        ]) {
          if (mode != OptionKeyMode.leftMeta) {
            await tester.tap(menuButton());
            await tester.pumpAndSettle();
          }
          expect(find.text(label), findsOneWidget);
          await tester.tap(optionKeyItem(mode));
          await tester.pumpAndSettle();

          verify(
            () => preferences.setString(
              TerminalSettingsCubit.optionKeyModeKey,
              mode.name,
            ),
          ).called(1);
          expect(tiles(tester).single.focusNode.hasFocus, isTrue);

          await tester.tap(menuButton());
          await tester.pumpAndSettle();
          for (final other in OptionKeyMode.values) {
            expect(checked(tester, other), other == mode);
          }
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
        }
      }, variant: macOS);
    });
  });
}
