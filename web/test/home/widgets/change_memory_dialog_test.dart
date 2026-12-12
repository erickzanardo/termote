import 'dart:async';

import 'package:containers_repository/containers_repository.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Container;
import 'package:mocktail/mocktail.dart';
import 'package:termote/home/home.dart';

import '../../helpers/helpers.dart';

void main() {
  final container = testContainer(memory: MemorySize.gb);

  group('ChangeMemoryDialog', () {
    late ChangeMemoryCubit cubit;

    setUp(() {
      cubit = MockChangeMemoryCubit();
      when(() => cubit.submit()).thenAnswer((_) async {});
    });

    Future<void> pumpDialog(WidgetTester tester, ChangeMemoryState state) {
      when(() => cubit.state).thenReturn(state);
      return tester.pumpApp(
        BlocProvider.value(value: cubit, child: const ChangeMemoryDialog()),
      );
    }

    const submitButton = Key('changeMemoryDialog_submit_button');
    const cancelButton = Key('changeMemoryDialog_cancel_button');
    const lowerWarning = Key('changeMemoryDialog_lowerWarning_text');

    testWidgets('renders the form', (tester) async {
      await pumpDialog(
        tester,
        ChangeMemoryState(container: container, memory: '1 GB'),
      );

      expect(find.text('Memory limit of alpha'), findsOneWidget);
      expect(
        find.text(
          'A running container gets the new limit right away, a stopped one '
          'when it starts. Its files and processes are kept.',
        ),
        findsOneWidget,
      );
      expect(
        find.text('A size with a unit, such as 512m or 2g.'),
        findsOneWidget,
      );
      expect(find.byKey(lowerWarning), findsNothing);
      expect(
        find.byKey(const Key('changeMemoryDialog_error_text')),
        findsNothing,
      );
      // The limit is unchanged.
      expect(
        tester.widget<FilledButton>(find.byKey(submitButton)).onPressed,
        isNull,
      );
    });

    testWidgets('forwards the edits and submissions', (tester) async {
      await pumpDialog(
        tester,
        ChangeMemoryState(container: container, memory: '2 GB'),
      );

      await tester.enterText(
        find.byKey(const Key('memoryField_textField')),
        '3g',
      );
      verify(() => cubit.memoryChanged('3g')).called(1);

      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.tap(find.byKey(submitButton));
      verify(() => cubit.submit()).called(2);
    });

    testWidgets('warns when lowering the limit', (tester) async {
      await pumpDialog(
        tester,
        ChangeMemoryState(container: container, memory: '512m'),
      );

      expect(find.byKey(lowerWarning), findsOneWidget);
      expect(find.textContaining('This lowers the limit.'), findsOneWidget);
    });

    testWidgets('shows only the field error for an invalid limit', (
      tester,
    ) async {
      await pumpDialog(
        tester,
        ChangeMemoryState(container: container, memory: '1k'),
      );

      expect(find.text('The minimum is 6 MB.'), findsOneWidget);
      expect(find.byKey(lowerWarning), findsNothing);
    });

    testWidgets('locks the form while saving', (tester) async {
      await pumpDialog(
        tester,
        ChangeMemoryState(
          container: container,
          memory: '2g',
          status: ChangeMemoryStatus.inProgress,
        ),
      );

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('memoryField_textField')))
            .enabled,
        isFalse,
      );
      expect(
        tester.widget<TextButton>(find.byKey(cancelButton)).onPressed,
        isNull,
      );
    });

    for (final (error, message, text) in [
      (ChangeMemoryError.invalid, 'too big', 'too big'),
      (
        ChangeMemoryError.invalid,
        null,
        'The server rejected the memory limit.',
      ),
      (ChangeMemoryError.notFound, null, 'The container no longer exists.'),
      (
        ChangeMemoryError.network,
        null,
        'Could not reach the server. Check your connection.',
      ),
      (
        ChangeMemoryError.unauthorized,
        null,
        'Your session has expired. Please log in again.',
      ),
      (
        ChangeMemoryError.unknown,
        null,
        'Something went wrong. Please try again.',
      ),
    ]) {
      testWidgets('shows the $error error (message: $message)', (tester) async {
        await pumpDialog(
          tester,
          ChangeMemoryState(
            container: container,
            memory: '2g',
            status: ChangeMemoryStatus.failure,
            error: error,
            errorMessage: message,
          ),
        );

        expect(find.text(text), findsOneWidget);
      });
    }
  });

  group('showChangeMemoryDialog', () {
    late ContainersRepository containersRepository;

    /// What the last opened dialog resolves to.
    late Future<Container?> result;

    setUp(() {
      containersRepository = MockContainersRepository();
      when(() => containersRepository.memoryLimits()).thenAnswer(
        (_) async => const MemoryLimits(
          defaultMemory: MemorySize.gb,
          min: 6 * MemorySize.mb,
          max: 2 * MemorySize.gb,
        ),
      );
    });

    Future<void> openDialog(WidgetTester tester) async {
      await tester.pumpApp(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => result = showChangeMemoryDialog(
                context,
                container: container,
              ),
              child: const Text('open'),
            ),
          ),
        ),
        containersRepository: containersRepository,
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('offers the presets within the server limits', (tester) async {
      await openDialog(tester);

      expect(find.widgetWithText(ChoiceChip, '2 GB'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, '4 GB'), findsNothing);
    });

    testWidgets('resolves to the updated container', (tester) async {
      final updated = testContainer(memory: 2 * MemorySize.gb);
      final completer = Completer<Container>();
      when(() => containersRepository.updateContainerMemory(any(), any()))
          .thenAnswer((_) => completer.future);
      await openDialog(tester);

      await tester.tap(find.widgetWithText(ChoiceChip, '2 GB'));
      await tester.pump();
      await tester.tap(
        find.byKey(const Key('changeMemoryDialog_submit_button')),
      );
      await tester.pump();

      // Cannot be dismissed while saving.
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      await navigator.maybePop();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(ChangeMemoryDialog), findsOneWidget);

      completer.complete(updated);
      await tester.pumpAndSettle();

      expect(find.byType(ChangeMemoryDialog), findsNothing);
      expect(await result, updated);
      verify(
        () =>
            containersRepository.updateContainerMemory('a1', 2 * MemorySize.gb),
      ).called(1);
    });

    testWidgets('resolves to null when cancelled', (tester) async {
      await openDialog(tester);

      await tester.tap(
        find.byKey(const Key('changeMemoryDialog_cancel_button')),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ChangeMemoryDialog), findsNothing);
      expect(await result, isNull);
    });
  });
}
