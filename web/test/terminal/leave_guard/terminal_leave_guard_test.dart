import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:termote/terminal/terminal.dart';

import '../../helpers/helpers.dart';

void main() {
  group('TerminalLeaveGuard', () {
    late MockBeforeUnloadPrompt beforeUnloadPrompt;
    late TerminalLeaveGuard guard;
    final owner = Object();

    setUp(() {
      beforeUnloadPrompt = MockBeforeUnloadPrompt();
      guard = TerminalLeaveGuard(beforeUnloadPrompt: beforeUnloadPrompt);
    });

    test('can be created with the platform prompt', () {
      expect(TerminalLeaveGuard().hasConnectedShell, isFalse);
    });

    group('setConnected', () {
      test('enables the browser prompt while a shell is connected', () {
        guard.setConnected(owner, connected: true);

        expect(guard.hasConnectedShell, isTrue);
        verify(beforeUnloadPrompt.enable).called(1);

        guard.setConnected(owner, connected: false);

        expect(guard.hasConnectedShell, isFalse);
        verify(beforeUnloadPrompt.disable).called(1);
      });

      test('keeps the browser prompt while another owner is connected', () {
        final other = Object();
        guard
          ..setConnected(owner, connected: true)
          ..setConnected(other, connected: true)
          ..setConnected(owner, connected: false);

        expect(guard.hasConnectedShell, isTrue);
        verifyNever(beforeUnloadPrompt.disable);
      });
    });

    group('confirmLeave', () {
      Future<BuildContext> pumpContext(WidgetTester tester) async {
        await tester.pumpApp(const SizedBox());
        return tester.element(find.byType(SizedBox));
      }

      Finder stayButton() =>
          find.byKey(const Key('leaveTerminalDialog_stay_button'));

      Finder leaveButton() =>
          find.byKey(const Key('leaveTerminalDialog_leave_button'));

      testWidgets('allows leaving without asking when no shell is connected', (
        tester,
      ) async {
        final context = await pumpContext(tester);

        final result = guard.confirmLeave(context);

        expect(result, isA<SynchronousFuture<bool>>());
        expect(await result, isTrue);
        expect(find.byType(LeaveTerminalDialog), findsNothing);
      });

      testWidgets('allows leaving once the user picks Leave', (tester) async {
        final context = await pumpContext(tester);
        guard.setConnected(owner, connected: true);

        final result = guard.confirmLeave(context);
        await tester.pumpAndSettle();
        expect(find.byType(LeaveTerminalDialog), findsOneWidget);
        await tester.tap(leaveButton());
        await tester.pumpAndSettle();

        expect(await result, isTrue);
      });

      testWidgets('refuses leaving once the user picks Stay', (tester) async {
        final context = await pumpContext(tester);
        guard.setConnected(owner, connected: true);

        final result = guard.confirmLeave(context);
        await tester.pumpAndSettle();
        await tester.tap(stayButton());
        await tester.pumpAndSettle();

        expect(await result, isFalse);
      });

      testWidgets('refuses leaving on Esc', (tester) async {
        final context = await pumpContext(tester);
        guard.setConnected(owner, connected: true);

        final result = guard.confirmLeave(context);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();

        expect(find.byType(LeaveTerminalDialog), findsNothing);
        expect(await result, isFalse);
      });

      testWidgets('shares one dialog between requests', (tester) async {
        final context = await pumpContext(tester);
        guard.setConnected(owner, connected: true);

        final first = guard.confirmLeave(context);
        final second = guard.confirmLeave(context);
        await tester.pumpAndSettle();
        expect(find.byType(LeaveTerminalDialog), findsOneWidget);
        await tester.tap(stayButton());
        await tester.pumpAndSettle();

        expect(await first, isFalse);
        expect(await second, isFalse);

        // A later request asks again.
        unawaited(guard.confirmLeave(context));
        await tester.pumpAndSettle();
        expect(find.byType(LeaveTerminalDialog), findsOneWidget);
      });
    });

    group('leave', () {
      testWidgets('navigates once the user agrees, without asking again', (
        tester,
      ) async {
        await tester.pumpApp(const SizedBox());
        final context = tester.element(find.byType(SizedBox));
        guard.setConnected(owner, connected: true);
        var navigations = 0;

        final done = guard.leave(context, () => navigations++);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('leaveTerminalDialog_leave_button')),
        );
        await tester.pumpAndSettle();
        await done;

        expect(navigations, equals(1));
        expect(await guard.confirmLeave(context), isTrue);
        // Only the next request is let through.
        unawaited(guard.confirmLeave(context));
        await tester.pumpAndSettle();
        expect(find.byType(LeaveTerminalDialog), findsOneWidget);
      });

      testWidgets('does not navigate when the user stays', (tester) async {
        await tester.pumpApp(const SizedBox());
        final context = tester.element(find.byType(SizedBox));
        guard.setConnected(owner, connected: true);
        var navigations = 0;

        final done = guard.leave(context, () => navigations++);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('leaveTerminalDialog_stay_button')),
        );
        await tester.pumpAndSettle();
        await done;

        expect(navigations, equals(0));
      });

      testWidgets('does not navigate once the context is gone', (tester) async {
        await tester.pumpApp(const SizedBox());
        final context = tester.element(find.byType(SizedBox));
        guard.setConnected(owner, connected: true);
        var navigations = 0;

        final done = guard.leave(context, () => navigations++);
        await tester.pumpAndSettle();
        // The page goes away while the dialog stays.
        await tester.pumpApp(const Placeholder());
        expect(context.mounted, isFalse);
        await tester.tap(
          find.byKey(const Key('leaveTerminalDialog_leave_button')),
        );
        await tester.pumpAndSettle();
        await done;

        expect(navigations, equals(0));
      });

      testWidgets('forgets the agreement once no shell is connected', (
        tester,
      ) async {
        await tester.pumpApp(const SizedBox());
        final context = tester.element(find.byType(SizedBox));
        guard.setConnected(owner, connected: true);

        final done = guard.leave(context, () {});
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('leaveTerminalDialog_leave_button')),
        );
        await tester.pumpAndSettle();
        await done;
        guard
          ..setConnected(owner, connected: false)
          ..setConnected(owner, connected: true);

        unawaited(guard.confirmLeave(context));
        await tester.pumpAndSettle();
        expect(find.byType(LeaveTerminalDialog), findsOneWidget);
      });
    });
  });
}
