import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:termote/home/home.dart';

import '../../helpers/helpers.dart';

void main() {
  group('ContainersList', () {
    late ContainersBloc bloc;

    setUp(() => bloc = MockContainersBloc());

    Future<void> pumpList(WidgetTester tester, ContainersState state) {
      when(() => bloc.state).thenReturn(state);
      return tester.pumpApp(
        Scaffold(
          body: BlocProvider.value(value: bloc, child: const ContainersList()),
        ),
      );
    }

    for (final status in [ContainersStatus.initial, ContainersStatus.loading]) {
      testWidgets('shows a spinner while $status with no containers', (
        tester,
      ) async {
        await pumpList(tester, ContainersState(status: status));
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
      });
    }

    testWidgets('shows the empty state', (tester) async {
      await pumpList(
        tester,
        const ContainersState(status: ContainersStatus.success),
      );
      expect(
        find.text('No containers yet. Create one to get started.'),
        findsOneWidget,
      );
    });

    for (final (error, message) in [
      (
        ContainersError.network,
        'Could not reach the server. Check your connection.',
      ),
      (
        ContainersError.unauthorized,
        'Your session has expired. Please log in again.',
      ),
      (ContainersError.notFound, 'The container no longer exists.'),
      (ContainersError.unknown, 'Something went wrong. Please try again.'),
    ]) {
      testWidgets('shows the $error error state', (tester) async {
        await pumpList(
          tester,
          ContainersState(
            status: ContainersStatus.failure,
            loadError: error,
            containers: [testContainer()],
          ),
        );
        expect(find.text(message), findsOneWidget);
        expect(find.byType(ContainerTile), findsNothing);
      });
    }

    testWidgets('retries loading from the error state', (tester) async {
      await pumpList(
        tester,
        const ContainersState(
          status: ContainersStatus.failure,
          loadError: ContainersError.network,
        ),
      );

      await tester.tap(find.byKey(const Key('containersList_retry_button')));

      verify(() => bloc.add(const ContainersRequested())).called(1);
    });

    testWidgets('lists the containers', (tester) async {
      await pumpList(
        tester,
        ContainersState(
          status: ContainersStatus.success,
          containers: [
            testContainer(),
            testContainer(id: 'b2', name: 'beta'),
          ],
          pendingIds: const {'b2'},
        ),
      );

      expect(find.byType(ContainerTile), findsNWidgets(2));
      expect(find.byType(LinearProgressIndicator), findsNothing);
      final tiles = tester.widgetList<ContainerTile>(
        find.byType(ContainerTile),
      );
      expect(tiles.map((tile) => tile.pending), [isFalse, isTrue]);
    });

    testWidgets('keeps the list while refreshing', (tester) async {
      await pumpList(
        tester,
        ContainersState(
          status: ContainersStatus.loading,
          containers: [testContainer()],
        ),
      );

      expect(find.byType(ContainerTile), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    });
  });
}
