import 'package:containers_repository/containers_repository.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Container;
import 'package:mocktail/mocktail.dart';
import 'package:termote/home/home.dart';

import '../../helpers/helpers.dart';

void main() {
  setUpAll(() => registerFallbackValue(const ContainersRequested()));

  group('ContainerTile', () {
    late ContainersBloc bloc;
    late GoRouter goRouter;
    late ContainersRepository containersRepository;

    setUp(() {
      bloc = MockContainersBloc();
      when(() => bloc.state).thenReturn(const ContainersState());
      goRouter = MockGoRouter();
      containersRepository = MockContainersRepository();
      when(() => containersRepository.memoryLimits())
          .thenAnswer((_) async => MemoryLimits.fallback);
    });

    Future<void> pumpTile(
      WidgetTester tester,
      Container container, {
      bool pending = false,
    }) {
      return tester.pumpApp(
        Scaffold(
          body: BlocProvider.value(
            value: bloc,
            child: ContainerTile(container: container, pending: pending),
          ),
        ),
        goRouter: goRouter,
        containersRepository: containersRepository,
      );
    }

    IconButton button(WidgetTester tester, String name) =>
        tester.widget<IconButton>(
          find.byKey(Key('containerTile_${name}_iconButton')),
        );

    testWidgets('shows the name, image, status and creation date', (
      tester,
    ) async {
      await pumpTile(tester, testContainer());

      expect(find.text('alpha'), findsOneWidget);
      expect(find.text('ubuntu:24.04'), findsOneWidget);
      expect(find.text('Running'), findsOneWidget);
      expect(find.text('Created Dec 9, 2026'), findsOneWidget);
      expect(find.text('No memory limit'), findsOneWidget);
    });

    testWidgets('shows the memory limit', (tester) async {
      await pumpTile(tester, testContainer(memory: 2 * MemorySize.gb));

      expect(find.text('Memory: 2 GB'), findsOneWidget);
    });

    testWidgets('refreshes the list once the memory is changed', (
      tester,
    ) async {
      when(() => containersRepository.updateContainerMemory(any(), any()))
          .thenAnswer((_) async => testContainer(memory: MemorySize.gb));
      await pumpTile(tester, testContainer());

      await tester.tap(
        find.byKey(const Key('containerTile_memory_iconButton')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Memory limit of alpha'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('memoryField_textField')),
        '1g',
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const Key('changeMemoryDialog_submit_button')),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ChangeMemoryDialog), findsNothing);
      verify(
        () => containersRepository.updateContainerMemory('a1', MemorySize.gb),
      ).called(1);
      verify(() => bloc.add(const ContainersRequested())).called(1);
    });

    testWidgets('does not refresh when the memory change is cancelled', (
      tester,
    ) async {
      await pumpTile(tester, testContainer());

      await tester.tap(
        find.byKey(const Key('containerTile_memory_iconButton')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('changeMemoryDialog_cancel_button')),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ChangeMemoryDialog), findsNothing);
      verifyNever(() => bloc.add(any()));
    });

    testWidgets('refreshes the list once the container is cloned', (
      tester,
    ) async {
      when(() => bloc.state).thenReturn(
        ContainersState(
          containers: [
            testContainer(),
            testContainer(id: 'b2', name: 'alpha-copy'),
          ],
        ),
      );
      when(
        () => containersRepository.cloneContainer(
          any(),
          name: any(named: 'name'),
        ),
      ).thenAnswer((_) async => testContainer(id: 'c3', name: 'alpha-copy-2'));
      await pumpTile(tester, testContainer());

      await tester.tap(find.byKey(const Key('containerTile_clone_iconButton')));
      await tester.pumpAndSettle();
      expect(find.text('Clone alpha'), findsOneWidget);

      await tester.tap(
        find.byKey(const Key('cloneContainerDialog_submit_button')),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CloneContainerDialog), findsNothing);
      // The prefilled name skips the names in the list.
      verify(
        () => containersRepository.cloneContainer('a1', name: 'alpha-copy-2'),
      ).called(1);
      verify(() => bloc.add(const ContainersRequested())).called(1);
    });

    testWidgets('does not refresh when the clone is cancelled', (tester) async {
      await pumpTile(tester, testContainer());

      await tester.tap(find.byKey(const Key('containerTile_clone_iconButton')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('cloneContainerDialog_cancel_button')),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CloneContainerDialog), findsNothing);
      verifyNever(() => bloc.add(any()));
    });

    testWidgets('announces the status as plain text', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpTile(tester, testContainer());

      final semantics = tester.widget<Semantics>(
        find
            .ancestor(of: find.byType(Chip), matching: find.byType(Semantics))
            .first,
      );
      expect(semantics.properties.label, 'Running');
      expect(semantics.excludeSemantics, isTrue);
      expect(
        tester.getSemantics(find.byType(ContainerTile)),
        isSemantics(hasCheckedState: false),
      );
      handle.dispose();
    });

    testWidgets('pauses a running container', (tester) async {
      await pumpTile(tester, testContainer());

      expect(
        find.byKey(const Key('containerTile_resume_iconButton')),
        findsNothing,
      );
      await tester.tap(find.byKey(const Key('containerTile_pause_iconButton')));

      verify(() => bloc.add(const ContainerPauseRequested('a1'))).called(1);
    });

    testWidgets('resumes a paused container', (tester) async {
      await pumpTile(tester, testContainer(status: ContainerStatus.stopped));

      expect(find.text('Paused'), findsOneWidget);
      expect(
        find.byKey(const Key('containerTile_pause_iconButton')),
        findsNothing,
      );
      await tester.tap(
        find.byKey(const Key('containerTile_resume_iconButton')),
      );

      verify(() => bloc.add(const ContainerResumeRequested('a1'))).called(1);
    });

    testWidgets('can resume a container in an unknown state', (tester) async {
      await pumpTile(tester, testContainer(status: ContainerStatus.unknown));

      expect(find.text('Unknown'), findsOneWidget);
      expect(
        find.byKey(const Key('containerTile_resume_iconButton')),
        findsOneWidget,
      );
    });

    testWidgets('opens the terminal of a running container', (tester) async {
      await pumpTile(tester, testContainer());

      await tester.tap(find.byKey(const Key('containerTile_open_iconButton')));

      verify(() => goRouter.go('/containers/a1/terminal?name=alpha')).called(1);
    });

    testWidgets('cannot open a container that is not running', (tester) async {
      await pumpTile(tester, testContainer(status: ContainerStatus.stopped));
      expect(button(tester, 'open').onPressed, isNull);
    });

    testWidgets('shows a spinner and disables actions while pending', (
      tester,
    ) async {
      await pumpTile(tester, testContainer(), pending: true);

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(
        find.byKey(const Key('containerTile_pause_iconButton')),
        findsNothing,
      );
      expect(button(tester, 'delete').onPressed, isNull);
      expect(button(tester, 'memory').onPressed, isNull);
      expect(button(tester, 'clone').onPressed, isNull);
      expect(button(tester, 'open').onPressed, isNull);
    });

    testWidgets('deletes the container once confirmed', (tester) async {
      await pumpTile(tester, testContainer());

      await tester.tap(
        find.byKey(const Key('containerTile_delete_iconButton')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Delete alpha?'), findsOneWidget);

      await tester.tap(
        find.byKey(const Key('deleteContainerDialog_confirm_button')),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      verify(() => bloc.add(const ContainerDeleteRequested('a1'))).called(1);
    });

    testWidgets('keeps the container when the deletion is cancelled', (
      tester,
    ) async {
      await pumpTile(tester, testContainer());

      await tester.tap(
        find.byKey(const Key('containerTile_delete_iconButton')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('deleteContainerDialog_cancel_button')),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      verifyNever(() => bloc.add(any()));
    });

    testWidgets('keeps the container when the dialog is dismissed', (
      tester,
    ) async {
      await pumpTile(tester, testContainer());

      await tester.tap(
        find.byKey(const Key('containerTile_delete_iconButton')),
      );
      await tester.pumpAndSettle();
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      verifyNever(() => bloc.add(any()));
    });
  });
}
