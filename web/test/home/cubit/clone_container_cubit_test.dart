import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:containers_repository/containers_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:termote/home/home.dart';

import '../../helpers/helpers.dart';

void main() {
  final source = testContainer();
  final copy = testContainer(id: 'b2', name: 'alpha-copy');

  group('CloneContainerCubit', () {
    late ContainersRepository containersRepository;

    setUp(() {
      containersRepository = MockContainersRepository();
      when(
        () => containersRepository.cloneContainer(
          any(),
          name: any(named: 'name'),
        ),
      ).thenAnswer((_) async => copy);
    });

    CloneContainerCubit buildCubit({Set<String> takenNames = const {}}) =>
        CloneContainerCubit(
          containersRepository: containersRepository,
          source: source,
          takenNames: takenNames,
        );

    test('prefills the default name', () {
      expect(
        buildCubit().state,
        CloneContainerState(source: source, name: 'alpha-copy'),
      );
    });

    test('skips taken names', () {
      expect(buildCubit(takenNames: {'alpha-copy'}).state.name, 'alpha-copy-2');
    });

    blocTest<CloneContainerCubit, CloneContainerState>(
      'updates the name',
      build: buildCubit,
      act: (cubit) => cubit.nameChanged('beta'),
      expect: () => [CloneContainerState(source: source, name: 'beta')],
    );

    blocTest<CloneContainerCubit, CloneContainerState>(
      'editing clears the previous error',
      build: buildCubit,
      seed: () => CloneContainerState(
        source: source,
        name: 'beta',
        status: CloneContainerStatus.failure,
        error: CloneContainerError.conflict,
      ),
      act: (cubit) => cubit.nameChanged('gamma'),
      expect: () => [CloneContainerState(source: source, name: 'gamma')],
    );

    blocTest<CloneContainerCubit, CloneContainerState>(
      'clones the container',
      build: buildCubit,
      seed: () => CloneContainerState(source: source, name: ' beta '),
      act: (cubit) => cubit.submit(),
      expect: () => [
        CloneContainerState(
          source: source,
          name: ' beta ',
          status: CloneContainerStatus.inProgress,
        ),
        CloneContainerState(
          source: source,
          name: ' beta ',
          status: CloneContainerStatus.success,
          container: copy,
        ),
      ],
      verify: (_) {
        verify(() => containersRepository.cloneContainer('a1', name: 'beta'))
            .called(1);
      },
    );

    blocTest<CloneContainerCubit, CloneContainerState>(
      'ignores an invalid name',
      build: buildCubit,
      seed: () => CloneContainerState(source: source, name: 'a'),
      act: (cubit) => cubit.submit(),
      expect: () => const <CloneContainerState>[],
      verify: (_) {
        verifyNever(
          () => containersRepository.cloneContainer(
            any(),
            name: any(named: 'name'),
          ),
        );
      },
    );

    test('clones only once when submitted twice', () async {
      final completer = Completer<Container>();
      when(
        () => containersRepository.cloneContainer(
          any(),
          name: any(named: 'name'),
        ),
      ).thenAnswer((_) => completer.future);
      final cubit = buildCubit();

      final first = cubit.submit();
      await cubit.submit();
      completer.complete(copy);
      await first;

      expect(cubit.state.status, CloneContainerStatus.success);
      verify(
        () => containersRepository.cloneContainer(
          any(),
          name: any(named: 'name'),
        ),
      ).called(1);
      await cubit.close();
    });

    test('emits nothing once closed while cloning', () async {
      final completer = Completer<Container>();
      when(
        () => containersRepository.cloneContainer(
          any(),
          name: any(named: 'name'),
        ),
      ).thenAnswer((_) => completer.future);
      final cubit = buildCubit();

      final submission = cubit.submit();
      await cubit.close();
      completer.complete(copy);

      await expectLater(submission, completes);
      expect(cubit.state.status, CloneContainerStatus.inProgress);
    });

    test('reports nothing once closed while cloning fails', () async {
      final completer = Completer<Container>();
      when(
        () => containersRepository.cloneContainer(
          any(),
          name: any(named: 'name'),
        ),
      ).thenAnswer((_) => completer.future);
      final cubit = buildCubit();

      final submission = cubit.submit();
      await cubit.close();
      completer.completeError(const ContainersNetworkFailure('e'));

      await expectLater(submission, completes);
      expect(cubit.state.status, CloneContainerStatus.inProgress);
    });

    for (final (failure, error, message) in [
      (
        const ContainerNameConflictFailure('e'),
        CloneContainerError.conflict,
        null,
      ),
      (
        const InvalidContainerFailure('e', message: 'bad name'),
        CloneContainerError.invalid,
        'bad name',
      ),
      (const ContainerNotFoundFailure('e'), CloneContainerError.notFound, null),
      (const ContainersNetworkFailure('e'), CloneContainerError.network, null),
      (
        const ContainersUnauthorizedFailure('e'),
        CloneContainerError.unauthorized,
        null,
      ),
      (
        const ContainerImageFailure('e', notFound: false),
        CloneContainerError.unknown,
        null,
      ),
      (const ContainersUnknownFailure('e'), CloneContainerError.unknown, null),
    ]) {
      blocTest<CloneContainerCubit, CloneContainerState>(
        'fails with $error on $failure',
        setUp: () => when(
          () => containersRepository.cloneContainer(
            any(),
            name: any(named: 'name'),
          ),
        ).thenThrow(failure),
        build: buildCubit,
        act: (cubit) => cubit.submit(),
        expect: () => [
          CloneContainerState(
            source: source,
            name: 'alpha-copy',
            status: CloneContainerStatus.inProgress,
          ),
          CloneContainerState(
            source: source,
            name: 'alpha-copy',
            status: CloneContainerStatus.failure,
            error: error,
            errorMessage: message,
          ),
        ],
        errors: () => [failure],
      );
    }
  });

  group('CloneContainerState', () {
    test('cannot be submitted while cloning or once cloned', () {
      final state = CloneContainerState(source: source, name: 'beta');
      expect(state.canSubmit, isTrue);
      for (final status in [
        CloneContainerStatus.inProgress,
        CloneContainerStatus.success,
      ]) {
        expect(state.copyWith(status: status).canSubmit, isFalse);
      }
    });
  });
}
