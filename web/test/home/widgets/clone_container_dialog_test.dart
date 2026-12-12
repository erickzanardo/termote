import 'dart:async';

import 'package:containers_repository/containers_repository.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Container;
import 'package:mocktail/mocktail.dart';
import 'package:termote/home/home.dart';

import '../../helpers/helpers.dart';

void main() {
  final source = testContainer();
  final copy = testContainer(id: 'b2', name: 'alpha-copy');

  const nameField = Key('cloneContainerDialog_name_textField');
  const submitButton = Key('cloneContainerDialog_submit_button');
  const cancelButton = Key('cloneContainerDialog_cancel_button');
  const errorText = Key('cloneContainerDialog_error_text');
  const inProgressText = Key('cloneContainerDialog_inProgress_text');

  group('CloneContainerDialog', () {
    late CloneContainerCubit cubit;

    setUp(() {
      cubit = MockCloneContainerCubit();
      when(() => cubit.submit()).thenAnswer((_) async {});
    });

    Future<void> pumpDialog(WidgetTester tester, CloneContainerState state) {
      when(() => cubit.state).thenReturn(state);
      return tester.pumpApp(
        BlocProvider.value(value: cubit, child: const CloneContainerDialog()),
      );
    }

    testWidgets('renders the form with the name prefilled', (tester) async {
      await pumpDialog(
        tester,
        CloneContainerState(source: source, name: 'alpha-copy'),
      );

      expect(find.text('Clone alpha'), findsOneWidget);
      expect(find.textContaining("a copy of this one's files"), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byKey(nameField)).controller!.text,
        'alpha-copy',
      );
      expect(find.byKey(errorText), findsNothing);
      expect(find.byKey(inProgressText), findsNothing);
      expect(
        tester.widget<FilledButton>(find.byKey(submitButton)).onPressed,
        isNotNull,
      );
    });

    testWidgets('forwards the edits and submissions', (tester) async {
      await pumpDialog(
        tester,
        CloneContainerState(source: source, name: 'alpha-copy'),
      );

      await tester.enterText(find.byKey(nameField), 'beta');
      verify(() => cubit.nameChanged('beta')).called(1);

      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.tap(find.byKey(submitButton));
      verify(() => cubit.submit()).called(2);
    });

    testWidgets('flags an invalid name', (tester) async {
      await pumpDialog(tester, CloneContainerState(source: source, name: '-x'));

      expect(find.textContaining('Use 2 to 63 letters'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byKey(submitButton)).onPressed,
        isNull,
      );
    });

    testWidgets('locks the form and shows progress while cloning', (
      tester,
    ) async {
      await pumpDialog(
        tester,
        CloneContainerState(
          source: source,
          name: 'alpha-copy',
          status: CloneContainerStatus.inProgress,
        ),
      );

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byKey(inProgressText), findsOneWidget);
      expect(tester.widget<TextField>(find.byKey(nameField)).enabled, isFalse);
      expect(
        tester.widget<FilledButton>(find.byKey(submitButton)).onPressed,
        isNull,
      );
      expect(
        tester.widget<TextButton>(find.byKey(cancelButton)).onPressed,
        isNull,
      );
    });

    for (final (error, message, text) in [
      (
        CloneContainerError.conflict,
        null,
        'A container with this name already exists.',
      ),
      (CloneContainerError.invalid, 'bad name', 'bad name'),
      (CloneContainerError.invalid, null, 'The server rejected the name.'),
      (CloneContainerError.notFound, null, 'The container no longer exists.'),
      (
        CloneContainerError.network,
        null,
        'Could not reach the server. Check your connection.',
      ),
      (
        CloneContainerError.unauthorized,
        null,
        'Your session has expired. Please log in again.',
      ),
      (
        CloneContainerError.unknown,
        null,
        'Something went wrong. Please try again.',
      ),
    ]) {
      testWidgets('shows the $error error (message: $message)', (tester) async {
        await pumpDialog(
          tester,
          CloneContainerState(
            source: source,
            name: 'alpha-copy',
            status: CloneContainerStatus.failure,
            error: error,
            errorMessage: message,
          ),
        );

        expect(find.text(text), findsOneWidget);
      });
    }
  });

  group('showCloneContainerDialog', () {
    late ContainersRepository containersRepository;

    /// What the last opened dialog resolves to.
    late Future<Container?> result;

    setUp(() {
      containersRepository = MockContainersRepository();
    });

    Future<void> openDialog(WidgetTester tester) async {
      await tester.pumpApp(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => result = showCloneContainerDialog(
                context,
                source: source,
                takenNames: {'alpha-copy'},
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

    testWidgets('resolves to the copy', (tester) async {
      final completer = Completer<Container>();
      when(
        () => containersRepository.cloneContainer(
          any(),
          name: any(named: 'name'),
        ),
      ).thenAnswer((_) => completer.future);
      await openDialog(tester);

      expect(find.text('alpha-copy-2'), findsOneWidget);
      await tester.tap(find.byKey(submitButton));
      await tester.pump();

      // Cannot be dismissed, nor submitted again, while cloning.
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      await navigator.maybePop();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(CloneContainerDialog), findsOneWidget);
      await tester.tap(find.byKey(submitButton));
      await tester.pump();

      completer.complete(copy);
      await tester.pumpAndSettle();

      expect(find.byType(CloneContainerDialog), findsNothing);
      expect(await result, copy);
      verify(
        () => containersRepository.cloneContainer('a1', name: 'alpha-copy-2'),
      ).called(1);
    });

    testWidgets('resolves to null when cancelled', (tester) async {
      await openDialog(tester);

      await tester.tap(find.byKey(cancelButton));
      await tester.pumpAndSettle();

      expect(find.byType(CloneContainerDialog), findsNothing);
      expect(await result, isNull);
    });
  });
}
