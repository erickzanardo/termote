import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:containers_repository/containers_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:termote/home/home.dart';

import '../../helpers/helpers.dart';

void main() {
  final container = testContainer(memory: MemorySize.gb);
  final updated = testContainer(memory: 2 * MemorySize.gb);

  const limits = MemoryLimits(
    defaultMemory: MemorySize.gb,
    min: 6 * MemorySize.mb,
    max: 4 * MemorySize.gb,
  );

  group('ChangeMemoryCubit', () {
    late ContainersRepository containersRepository;

    setUp(() {
      containersRepository = MockContainersRepository();
      when(() => containersRepository.updateContainerMemory(any(), any()))
          .thenAnswer((_) async => updated);
      when(() => containersRepository.memoryLimits())
          .thenAnswer((_) async => limits);
    });

    ChangeMemoryCubit buildCubit([Container? target]) => ChangeMemoryCubit(
      containersRepository: containersRepository,
      container: target ?? container,
    );

    test('starts from the current limit', () {
      expect(
        buildCubit().state,
        ChangeMemoryState(container: container, memory: '1 GB'),
      );
    });

    test('starts blank for an unlimited container', () {
      expect(buildCubit(testContainer()).state.memory, isEmpty);
    });

    blocTest<ChangeMemoryCubit, ChangeMemoryState>(
      'updates the memory',
      build: buildCubit,
      act: (cubit) => cubit.memoryChanged('2g'),
      expect: () => [ChangeMemoryState(container: container, memory: '2g')],
    );

    blocTest<ChangeMemoryCubit, ChangeMemoryState>(
      'editing clears the previous error',
      build: buildCubit,
      seed: () => ChangeMemoryState(
        container: container,
        memory: '2g',
        status: ChangeMemoryStatus.failure,
        error: ChangeMemoryError.invalid,
        errorMessage: 'too big',
      ),
      act: (cubit) => cubit.memoryChanged('3g'),
      expect: () => [ChangeMemoryState(container: container, memory: '3g')],
    );

    blocTest<ChangeMemoryCubit, ChangeMemoryState>(
      'loads the limits',
      build: buildCubit,
      act: (cubit) => cubit.loadMemoryLimits(),
      expect: () => [
        ChangeMemoryState(
          container: container,
          memory: '1 GB',
          memoryLimits: limits,
        ),
      ],
    );

    blocTest<ChangeMemoryCubit, ChangeMemoryState>(
      'keeps the fallback limits when loading fails',
      setUp: () =>
          when(() => containersRepository.memoryLimits())
              .thenThrow(const ContainersNetworkFailure('e')),
      build: buildCubit,
      act: (cubit) => cubit.loadMemoryLimits(),
      expect: () => const <ChangeMemoryState>[],
      errors: () => [isA<ContainersNetworkFailure>()],
    );

    test('emits nothing once closed while loading the limits', () async {
      final completer = Completer<MemoryLimits>();
      when(() => containersRepository.memoryLimits())
          .thenAnswer((_) => completer.future);
      final cubit = buildCubit();

      final loading = cubit.loadMemoryLimits();
      await cubit.close();
      completer.complete(limits);

      await expectLater(loading, completes);
      expect(cubit.state.memoryLimits, MemoryLimits.fallback);
    });

    test('reports nothing once closed while the limits fail', () async {
      final completer = Completer<MemoryLimits>();
      when(() => containersRepository.memoryLimits())
          .thenAnswer((_) => completer.future);
      final cubit = buildCubit();

      final loading = cubit.loadMemoryLimits();
      await cubit.close();
      completer.completeError(const ContainersNetworkFailure('e'));

      await expectLater(loading, completes);
    });

    blocTest<ChangeMemoryCubit, ChangeMemoryState>(
      'saves the new limit',
      build: buildCubit,
      seed: () => ChangeMemoryState(container: container, memory: '2 GB'),
      act: (cubit) => cubit.submit(),
      expect: () => [
        ChangeMemoryState(
          container: container,
          memory: '2 GB',
          status: ChangeMemoryStatus.inProgress,
        ),
        ChangeMemoryState(
          container: updated,
          memory: '2 GB',
          status: ChangeMemoryStatus.success,
        ),
      ],
      verify: (_) {
        verify(
          () => containersRepository.updateContainerMemory(
            container.id,
            2 * MemorySize.gb,
          ),
        ).called(1);
      },
    );

    blocTest<ChangeMemoryCubit, ChangeMemoryState>(
      'ignores a submission it cannot send',
      build: buildCubit,
      act: (cubit) => cubit.submit(),
      expect: () => const <ChangeMemoryState>[],
      verify: (_) {
        verifyNever(
          () => containersRepository.updateContainerMemory(any(), any()),
        );
      },
    );

    test('emits nothing once closed while saving', () async {
      final completer = Completer<Container>();
      when(() => containersRepository.updateContainerMemory(any(), any()))
          .thenAnswer((_) => completer.future);
      final cubit = buildCubit()..memoryChanged('2g');

      final submission = cubit.submit();
      await cubit.close();
      completer.complete(updated);

      await expectLater(submission, completes);
      expect(cubit.state.status, ChangeMemoryStatus.inProgress);
    });

    test('reports nothing once closed while saving fails', () async {
      final completer = Completer<Container>();
      when(() => containersRepository.updateContainerMemory(any(), any()))
          .thenAnswer((_) => completer.future);
      final cubit = buildCubit()..memoryChanged('2g');

      final submission = cubit.submit();
      await cubit.close();
      completer.completeError(const ContainersNetworkFailure('e'));

      await expectLater(submission, completes);
      expect(cubit.state.status, ChangeMemoryStatus.inProgress);
    });

    for (final (failure, error, message) in [
      (
        const InvalidContainerFailure('e', message: 'too big'),
        ChangeMemoryError.invalid,
        'too big',
      ),
      (const InvalidContainerFailure('e'), ChangeMemoryError.invalid, null),
      (const ContainerNotFoundFailure('e'), ChangeMemoryError.notFound, null),
      (const ContainersNetworkFailure('e'), ChangeMemoryError.network, null),
      (
        const ContainersUnauthorizedFailure('e'),
        ChangeMemoryError.unauthorized,
        null,
      ),
      (
        const ContainerNameConflictFailure('e'),
        ChangeMemoryError.unknown,
        null,
      ),
      (
        const ContainerImageFailure('e', notFound: true),
        ChangeMemoryError.unknown,
        null,
      ),
      (const ContainersUnknownFailure('e'), ChangeMemoryError.unknown, null),
    ]) {
      blocTest<ChangeMemoryCubit, ChangeMemoryState>(
        'fails with $error on $failure',
        setUp: () =>
            when(() => containersRepository.updateContainerMemory(any(), any()))
                .thenThrow(failure),
        build: buildCubit,
        seed: () => ChangeMemoryState(container: container, memory: '2g'),
        act: (cubit) => cubit.submit(),
        expect: () => [
          ChangeMemoryState(
            container: container,
            memory: '2g',
            status: ChangeMemoryStatus.inProgress,
          ),
          ChangeMemoryState(
            container: container,
            memory: '2g',
            status: ChangeMemoryStatus.failure,
            error: error,
            errorMessage: message,
          ),
        ],
        errors: () => [failure],
      );
    }
  });

  group('ChangeMemoryState', () {
    ChangeMemoryState state(
      String memory, {
      int current = MemorySize.gb,
      ChangeMemoryStatus status = ChangeMemoryStatus.initial,
    }) => ChangeMemoryState(
      container: testContainer(memory: current),
      memory: memory,
      memoryLimits: limits,
      status: status,
    );

    test('memoryError ignores a blank memory', () {
      expect(state('').memoryError, isNull);
      expect(state('5g').memoryError, MemoryInputError.tooLarge);
    });

    test('isLowering is set below the current limit', () {
      expect(state('512m').isLowering, isTrue);
      expect(state('2g').isLowering, isFalse);
      expect(state('1g').isLowering, isFalse);
      expect(state('lots').isLowering, isFalse);
    });

    test('isLowering is set for any limit on an unlimited container', () {
      expect(state('64g', current: 0).isLowering, isTrue);
    });

    test('canSubmit requires a new, valid limit and no pending save', () {
      expect(state('2g').canSubmit, isTrue);
      expect(state('').canSubmit, isFalse);
      expect(state('lots').canSubmit, isFalse);
      expect(state('5g').canSubmit, isFalse);
      expect(state('1 GB').canSubmit, isFalse);
      expect(
        state('2g', status: ChangeMemoryStatus.inProgress).canSubmit,
        isFalse,
      );
      expect(
        state('2g', status: ChangeMemoryStatus.success).canSubmit,
        isFalse,
      );
      expect(state('2g', status: ChangeMemoryStatus.failure).canSubmit, isTrue);
    });
  });
}
