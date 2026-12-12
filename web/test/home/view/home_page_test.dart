import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:containers_repository/containers_repository.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Container;
import 'package:mocktail/mocktail.dart';
import 'package:termote/app/app.dart';
import 'package:termote/home/home.dart';

import '../../helpers/helpers.dart';

void main() {
  group('HomePage', () {
    testWidgets('loads the containers', (tester) async {
      final containersRepository = MockContainersRepository();
      when(containersRepository.listContainers)
          .thenAnswer((_) async => [testContainer()]);

      await tester.pumpApp(
        const HomePage(),
        containersRepository: containersRepository,
      );
      await tester.pumpAndSettle();

      expect(find.byType(HomeView), findsOneWidget);
      expect(find.byType(ContainerTile), findsOneWidget);
      verify(containersRepository.listContainers).called(1);
    });
  });

  group('HomeView', () {
    late ContainersBloc bloc;
    late ContainersRepository containersRepository;

    const loaded = ContainersState(status: ContainersStatus.success);

    setUp(() {
      bloc = MockContainersBloc();
      when(() => bloc.state).thenReturn(loaded);
      containersRepository = MockContainersRepository();
      when(() => containersRepository.memoryLimits())
          .thenAnswer((_) async => MemoryLimits.fallback);
    });

    Future<void> pumpView(WidgetTester tester) => tester.pumpApp(
      BlocProvider.value(value: bloc, child: const HomeView()),
      containersRepository: containersRepository,
    );

    testWidgets('renders the title, list and logout button', (tester) async {
      await pumpView(tester);

      expect(find.text('Containers'), findsOneWidget);
      expect(find.byType(ContainersList), findsOneWidget);
      expect(find.byType(LogoutButton), findsOneWidget);
    });

    testWidgets('refreshes the containers', (tester) async {
      await pumpView(tester);

      await tester.tap(find.byKey(const Key('homeView_refresh_iconButton')));

      verify(() => bloc.add(const ContainersRequested())).called(1);
    });

    testWidgets('tells the user when an action fails', (tester) async {
      final states = StreamController<ContainersState>();
      addTearDown(states.close);
      whenListen(bloc, states.stream, initialState: loaded);
      await pumpView(tester);

      states.add(loaded.copyWith(actionError: () => ContainersError.notFound));
      await tester.pump();

      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.text('The container no longer exists.'), findsOneWidget);

      // Clearing the error at the start of the next action shows nothing.
      states.add(loaded);
      await tester.pump();
      expect(find.text('The container no longer exists.'), findsOneWidget);
    });

    testWidgets('refreshes the list once a container is created', (
      tester,
    ) async {
      when(
        () => containersRepository.createContainer(
          name: any(named: 'name'),
          image: any(named: 'image'),
          memory: any(named: 'memory'),
        ),
      ).thenAnswer((_) async => testContainer());
      await pumpView(tester);

      await tester.tap(find.byKey(const Key('homeView_create_fab')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('createContainerDialog_name_textField')),
        'alpha',
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const Key('createContainerDialog_submit_button')),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CreateContainerDialog), findsNothing);
      verify(() => bloc.add(const ContainersRequested())).called(1);
    });

    testWidgets('does not refresh when the creation is cancelled', (
      tester,
    ) async {
      await pumpView(tester);

      await tester.tap(find.byKey(const Key('homeView_create_fab')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('createContainerDialog_cancel_button')),
      );
      await tester.pumpAndSettle();

      verifyNever(() => bloc.add(const ContainersRequested()));
    });
  });
}
