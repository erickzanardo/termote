import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:containers_repository/containers_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:termote/home/home.dart';

import '../../helpers/helpers.dart';

void main() {
  final running = Container(
    id: 'a1',
    name: 'alpha',
    image: 'ubuntu:24.04',
    status: ContainerStatus.running,
    createdAt: DateTime.utc(2026, 12),
  );
  final stopped = running.copyWith(status: ContainerStatus.stopped);

  group('ContainersBloc', () {
    late ContainersRepository containersRepository;

    setUp(() {
      containersRepository = MockContainersRepository();
      when(() => containersRepository.listContainers())
          .thenAnswer((_) async => [running]);
      when(() => containersRepository.pauseContainer(any()))
          .thenAnswer((_) async {});
      when(() => containersRepository.resumeContainer(any()))
          .thenAnswer((_) async {});
      when(() => containersRepository.deleteContainer(any()))
          .thenAnswer((_) async {});
    });

    ContainersBloc buildBloc() =>
        ContainersBloc(containersRepository: containersRepository);

    test('initial state is empty', () {
      expect(buildBloc().state, equals(const ContainersState()));
    });

    group('ContainersRequested', () {
      blocTest<ContainersBloc, ContainersState>(
        'loads the containers',
        build: buildBloc,
        act: (bloc) => bloc.add(const ContainersRequested()),
        expect: () => [
          const ContainersState(status: ContainersStatus.loading),
          ContainersState(
            status: ContainersStatus.success,
            containers: [running],
          ),
        ],
      );

      blocTest<ContainersBloc, ContainersState>(
        'keeps the current list while refreshing',
        build: buildBloc,
        seed: () => ContainersState(
          status: ContainersStatus.success,
          containers: [stopped],
        ),
        act: (bloc) => bloc.add(const ContainersRequested()),
        expect: () => [
          ContainersState(
            status: ContainersStatus.loading,
            containers: [stopped],
          ),
          ContainersState(
            status: ContainersStatus.success,
            containers: [running],
          ),
        ],
      );

      blocTest<ContainersBloc, ContainersState>(
        'clears the previous error once loaded',
        build: buildBloc,
        seed: () => const ContainersState(
          status: ContainersStatus.failure,
          loadError: ContainersError.network,
        ),
        act: (bloc) => bloc.add(const ContainersRequested()),
        expect: () => [
          const ContainersState(
            status: ContainersStatus.loading,
            loadError: ContainersError.network,
          ),
          ContainersState(
            status: ContainersStatus.success,
            containers: [running],
          ),
        ],
      );

      for (final (failure, error) in [
        (const ContainersNetworkFailure('e'), ContainersError.network),
        (
          const ContainersUnauthorizedFailure('e'),
          ContainersError.unauthorized,
        ),
        (const ContainerNotFoundFailure('e'), ContainersError.notFound),
        (const ContainersUnknownFailure('e'), ContainersError.unknown),
        (const ContainerNameConflictFailure('e'), ContainersError.unknown),
        (const InvalidContainerFailure('e'), ContainersError.unknown),
        (
          const ContainerImageFailure('e', notFound: true),
          ContainersError.unknown,
        ),
      ]) {
        blocTest<ContainersBloc, ContainersState>(
          'fails with $error on $failure',
          setUp: () {
            when(() => containersRepository.listContainers())
                .thenThrow(failure);
          },
          build: buildBloc,
          act: (bloc) => bloc.add(const ContainersRequested()),
          expect: () => [
            const ContainersState(status: ContainersStatus.loading),
            ContainersState(status: ContainersStatus.failure, loadError: error),
          ],
          errors: () => [failure],
        );
      }
    });

    group('overlapping fetches', () {
      late Completer<List<Container>> slow;
      late Completer<List<Container>> fast;

      // Built inside the bloc test zone: errors do not cross zones.
      ContainersBloc buildWithTwoFetches() {
        slow = Completer();
        fast = Completer();
        final responses = [slow.future, fast.future];
        when(() => containersRepository.listContainers())
            .thenAnswer((_) => responses.removeAt(0));
        return buildBloc();
      }

      Future<void> requestTwice(ContainersBloc bloc) async {
        bloc
          ..add(const ContainersRequested())
          ..add(const ContainersRequested());
        await Future<void>.delayed(Duration.zero);
        fast.complete([stopped]);
        await Future<void>.delayed(Duration.zero);
      }

      final latest = [
        const ContainersState(status: ContainersStatus.loading),
        ContainersState(
          status: ContainersStatus.success,
          containers: [stopped],
        ),
      ];

      blocTest<ContainersBloc, ContainersState>(
        'drops the list of an older fetch that finishes last',
        build: buildWithTwoFetches,
        act: (bloc) async {
          await requestTwice(bloc);
          slow.complete([running]);
        },
        expect: () => latest,
      );

      blocTest<ContainersBloc, ContainersState>(
        'drops the failure of an older fetch that finishes last',
        build: buildWithTwoFetches,
        act: (bloc) async {
          await requestTwice(bloc);
          slow.completeError(const ContainersNetworkFailure('e'));
        },
        expect: () => latest,
      );
    });

    final loaded = ContainersState(
      status: ContainersStatus.success,
      containers: [running],
    );

    for (final (name, event, call) in [
      (
        'pauses',
        const ContainerPauseRequested('a1'),
        (ContainersRepository r) => r.pauseContainer('a1'),
      ),
      (
        'resumes',
        const ContainerResumeRequested('a1'),
        (ContainersRepository r) => r.resumeContainer('a1'),
      ),
      (
        'deletes',
        const ContainerDeleteRequested('a1'),
        (ContainersRepository r) => r.deleteContainer('a1'),
      ),
    ]) {
      group(event.runtimeType.toString(), () {
        blocTest<ContainersBloc, ContainersState>(
          '$name the container and refreshes the list',
          setUp: () {
            when(() => containersRepository.listContainers())
                .thenAnswer((_) async => [stopped]);
          },
          build: buildBloc,
          seed: () => loaded,
          act: (bloc) => bloc.add(event),
          expect: () => [
            loaded.copyWith(pendingIds: {'a1'}),
            loaded.copyWith(pendingIds: {'a1'}, containers: [stopped]),
            loaded.copyWith(containers: [stopped]),
          ],
          verify: (_) => verify(() => call(containersRepository)).called(1),
        );

        blocTest<ContainersBloc, ContainersState>(
          'reports a failure and still refreshes the list',
          setUp: () {
            when(() => call(containersRepository))
                .thenThrow(const ContainerNotFoundFailure('e'));
            when(() => containersRepository.listContainers())
                .thenAnswer((_) async => []);
          },
          build: buildBloc,
          seed: () => loaded,
          act: (bloc) => bloc.add(event),
          expect: () => [
            loaded.copyWith(pendingIds: {'a1'}),
            loaded.copyWith(pendingIds: {'a1'}, containers: []),
            loaded.copyWith(
              containers: [],
              actionError: () => ContainersError.notFound,
            ),
          ],
          errors: () => [const ContainerNotFoundFailure('e')],
        );
      });
    }

    blocTest<ContainersBloc, ContainersState>(
      'clears the previous action error when an action starts',
      build: buildBloc,
      seed: () => loaded.copyWith(actionError: () => ContainersError.network),
      act: (bloc) => bloc.add(const ContainerPauseRequested('a1')),
      // The refreshed list is unchanged, so it emits no state of its own.
      expect: () => [
        loaded.copyWith(pendingIds: {'a1'}),
        loaded,
      ],
    );

    blocTest<ContainersBloc, ContainersState>(
      'ignores an action on a container with one already running',
      build: buildBloc,
      seed: () => loaded.copyWith(pendingIds: {'a1'}),
      act: (bloc) => bloc.add(const ContainerDeleteRequested('a1')),
      expect: () => const <ContainersState>[],
      verify: (_) {
        verifyNever(() => containersRepository.deleteContainer(any()));
      },
    );

    blocTest<ContainersBloc, ContainersState>(
      'reports when the refresh after an action fails',
      setUp: () {
        when(() => containersRepository.listContainers())
            .thenThrow(const ContainersNetworkFailure('e'));
      },
      build: buildBloc,
      seed: () => loaded,
      act: (bloc) => bloc.add(const ContainerPauseRequested('a1')),
      expect: () => [
        loaded.copyWith(pendingIds: {'a1'}),
        loaded.copyWith(
          pendingIds: {'a1'},
          status: ContainersStatus.failure,
          loadError: () => ContainersError.network,
        ),
        loaded.copyWith(
          status: ContainersStatus.failure,
          loadError: () => ContainersError.network,
        ),
      ],
      errors: () => [const ContainersNetworkFailure('e')],
    );
  });

  group('ContainersEvent', () {
    test('supports value equality', () {
      // Distinct instances, so equality goes through props.
      // ignore: prefer_const_constructors
      expect(ContainersRequested(), equals(ContainersRequested()));
      expect(
        const ContainerPauseRequested('a'),
        equals(const ContainerPauseRequested('a')),
      );
      expect(
        const ContainerResumeRequested('a'),
        equals(const ContainerResumeRequested('a')),
      );
      expect(
        const ContainerDeleteRequested('a'),
        equals(const ContainerDeleteRequested('a')),
      );
    });
  });
}
