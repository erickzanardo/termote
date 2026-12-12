import 'dart:async';

import 'package:containers_repository/containers_repository.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Container;
import 'package:mocktail/mocktail.dart';
import 'package:termote/home/home.dart';

import '../../helpers/helpers.dart';

void main() {
  group('CreateContainerDialog', () {
    late CreateContainerCubit cubit;

    setUp(() {
      cubit = MockCreateContainerCubit();
      when(() => cubit.submit()).thenAnswer((_) async {});
    });

    Future<void> pumpDialog(
      WidgetTester tester, [
      CreateContainerState state = const CreateContainerState(),
    ]) {
      when(() => cubit.state).thenReturn(state);
      return tester.pumpApp(
        BlocProvider.value(value: cubit, child: const CreateContainerDialog()),
      );
    }

    const nameField = Key('createContainerDialog_name_textField');
    const imageField = Key('createContainerDialog_image_textField');
    const submitButton = Key('createContainerDialog_submit_button');
    const cancelButton = Key('createContainerDialog_cancel_button');

    testWidgets('renders the form', (tester) async {
      await pumpDialog(tester);

      expect(find.text('New container'), findsOneWidget);
      expect(find.text('Name'), findsOneWidget);
      expect(find.text('Image (optional)'), findsOneWidget);
      expect(
        find.text("Leave blank to use the server's default image."),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('createContainerDialog_error_text')),
        findsNothing,
      );
    });

    testWidgets('forwards the edits to the cubit', (tester) async {
      await pumpDialog(tester);

      await tester.enterText(find.byKey(nameField), 'alpha');
      await tester.enterText(find.byKey(imageField), 'alpine');

      verify(() => cubit.nameChanged('alpha')).called(1);
      verify(() => cubit.imageChanged('alpine')).called(1);
    });

    testWidgets('shows and forwards the memory limit', (tester) async {
      await pumpDialog(
        tester,
        const CreateContainerState(name: 'alpha', memory: '1 GB'),
      );

      expect(find.text('Memory limit'), findsOneWidget);
      expect(
        find.text(
          'A size with a unit, such as 512m or 2g. '
          "Leave blank for the server's default.",
        ),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const Key('memoryField_textField')),
        '2g',
      );
      verify(() => cubit.memoryChanged('2g')).called(1);

      await tester.testTextInput.receiveAction(TextInputAction.done);
      verify(() => cubit.submit()).called(1);
    });

    testWidgets('shows why a memory limit is invalid', (tester) async {
      await pumpDialog(
        tester,
        const CreateContainerState(name: 'alpha', memory: 'lots'),
      );

      expect(
        find.text('Enter a size with a unit, such as 512m or 2g.'),
        findsOneWidget,
      );
      expect(
        tester.widget<FilledButton>(find.byKey(submitButton)).onPressed,
        isNull,
      );
    });

    testWidgets('shows why a name is invalid', (tester) async {
      await pumpDialog(tester, const CreateContainerState(name: '-a'));

      expect(find.textContaining('Use 2 to 63 letters'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byKey(submitButton)).onPressed,
        isNull,
      );
    });

    testWidgets('submits with the button', (tester) async {
      await pumpDialog(tester, const CreateContainerState(name: 'alpha'));

      await tester.tap(find.byKey(submitButton));

      verify(() => cubit.submit()).called(1);
    });

    testWidgets('submits from the image field', (tester) async {
      await pumpDialog(tester, const CreateContainerState(name: 'alpha'));

      await tester.showKeyboard(find.byKey(imageField));
      await tester.testTextInput.receiveAction(TextInputAction.done);

      verify(() => cubit.submit()).called(1);
    });

    testWidgets('locks the form while creating', (tester) async {
      await pumpDialog(
        tester,
        const CreateContainerState(
          name: 'alpha',
          status: CreateContainerStatus.inProgress,
        ),
      );

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(tester.widget<TextField>(find.byKey(nameField)).enabled, isFalse);
      expect(
        find.text(
          'Creating the container. '
          'Pulling a new image can take a few minutes.',
        ),
        findsOneWidget,
      );
      expect(
        tester.widget<TextButton>(find.byKey(cancelButton)).onPressed,
        isNull,
      );
    });

    for (final (error, message, text) in [
      (
        CreateContainerError.conflict,
        null,
        'A container with this name already exists.',
      ),
      (
        CreateContainerError.invalid,
        'invalid image reference',
        'invalid image reference',
      ),
      (
        CreateContainerError.invalid,
        null,
        'The server rejected the name or image.',
      ),
      (
        CreateContainerError.imageNotFound,
        'image "nope:1" not found',
        'image "nope:1" not found',
      ),
      (
        CreateContainerError.imageNotFound,
        null,
        'The image was not found, or it requires registry credentials.',
      ),
      (
        CreateContainerError.imagePull,
        null,
        "Could not pull the image. Check the server's connection to the "
            'registry and try again.',
      ),
      (
        CreateContainerError.network,
        null,
        'Could not reach the server. Check your connection.',
      ),
      (
        CreateContainerError.unauthorized,
        null,
        'Your session has expired. Please log in again.',
      ),
      (
        CreateContainerError.unknown,
        null,
        'Something went wrong. Please try again.',
      ),
    ]) {
      testWidgets('shows the $error error (message: $message)', (tester) async {
        await pumpDialog(
          tester,
          CreateContainerState(
            name: 'alpha',
            status: CreateContainerStatus.failure,
            error: error,
            errorMessage: message,
          ),
        );

        expect(find.text(text), findsOneWidget);
      });
    }
  });

  group('showCreateContainerDialog', () {
    late ContainersRepository containersRepository;

    /// What the last opened dialog resolves to.
    late Future<Container?> result;

    setUp(() {
      containersRepository = MockContainersRepository();
      when(() => containersRepository.memoryLimits()).thenAnswer(
        (_) async => const MemoryLimits(
          defaultMemory: MemorySize.gb,
          min: 6 * MemorySize.mb,
          max: 4 * MemorySize.gb,
        ),
      );
    });

    Future<void> openDialog(WidgetTester tester) async {
      await tester.pumpApp(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => result = showCreateContainerDialog(context),
              child: const Text('open'),
            ),
          ),
        ),
        containersRepository: containersRepository,
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('resolves to the created container', (tester) async {
      final created = testContainer();
      final completer = Completer<Container>();
      when(
        () => containersRepository.createContainer(
          name: any(named: 'name'),
          image: any(named: 'image'),
          memory: any(named: 'memory'),
        ),
      ).thenAnswer((_) => completer.future);
      await openDialog(tester);

      await tester.enterText(
        find.byKey(const Key('createContainerDialog_name_textField')),
        'alpha',
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const Key('createContainerDialog_submit_button')),
      );
      await tester.pump();
      expect(find.byType(CreateContainerDialog), findsOneWidget);

      completer.complete(created);
      await tester.pumpAndSettle();

      expect(find.byType(CreateContainerDialog), findsNothing);
      expect(await result, created);
      // With the default memory limit filled in.
      verify(
        () => containersRepository.createContainer(
          name: 'alpha',
          memory: MemorySize.gb,
        ),
      ).called(1);
    });

    testWidgets('cannot be dismissed while creating', (tester) async {
      final created = testContainer();
      final completer = Completer<Container>();
      when(
        () => containersRepository.createContainer(
          name: any(named: 'name'),
          image: any(named: 'image'),
          memory: any(named: 'memory'),
        ),
      ).thenAnswer((_) => completer.future);
      await openDialog(tester);
      await tester.enterText(
        find.byKey(const Key('createContainerDialog_name_textField')),
        'alpha',
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const Key('createContainerDialog_submit_button')),
      );
      await tester.pump();

      // The spinner never settles, so pump past the dismiss animations.
      await tester.tapAt(Offset.zero);
      await tester.pump(const Duration(seconds: 1));
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      await navigator.maybePop();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(CreateContainerDialog), findsOneWidget);

      completer.complete(created);
      await tester.pumpAndSettle();

      expect(find.byType(CreateContainerDialog), findsNothing);
      expect(await result, created);
    });

    testWidgets('can be closed with back while idle', (tester) async {
      await openDialog(tester);

      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      await navigator.maybePop();
      await tester.pumpAndSettle();

      expect(find.byType(CreateContainerDialog), findsNothing);
      expect(await result, isNull);
    });

    testWidgets('resolves to null when cancelled', (tester) async {
      await openDialog(tester);

      await tester.tap(
        find.byKey(const Key('createContainerDialog_cancel_button')),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CreateContainerDialog), findsNothing);
      expect(await result, isNull);
    });
  });
}
