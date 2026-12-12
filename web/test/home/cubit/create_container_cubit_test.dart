import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:containers_repository/containers_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:termote/home/home.dart';

import '../../helpers/helpers.dart';

void main() {
  final created = Container(
    id: 'a1',
    name: 'alpha',
    image: 'ubuntu:24.04',
    status: ContainerStatus.running,
    createdAt: DateTime.utc(2026, 12),
  );

  group('CreateContainerCubit', () {
    late ContainersRepository containersRepository;

    setUp(() {
      containersRepository = MockContainersRepository();
      when(
        () => containersRepository.createContainer(
          name: any(named: 'name'),
          image: any(named: 'image'),
          memory: any(named: 'memory'),
        ),
      ).thenAnswer((_) async => created);
    });

    CreateContainerCubit buildCubit() =>
        CreateContainerCubit(containersRepository: containersRepository);

    const filled = CreateContainerState(name: 'alpha');

    test('initial state is empty', () {
      expect(buildCubit().state, equals(const CreateContainerState()));
    });

    blocTest<CreateContainerCubit, CreateContainerState>(
      'updates the name',
      build: buildCubit,
      act: (cubit) => cubit.nameChanged('alpha'),
      expect: () => const [CreateContainerState(name: 'alpha')],
    );

    blocTest<CreateContainerCubit, CreateContainerState>(
      'updates the image',
      build: buildCubit,
      act: (cubit) => cubit.imageChanged('alpine'),
      expect: () => const [CreateContainerState(image: 'alpine')],
    );

    blocTest<CreateContainerCubit, CreateContainerState>(
      'editing a field clears the previous error',
      build: buildCubit,
      seed: () => const CreateContainerState(
        name: 'alpha',
        status: CreateContainerStatus.failure,
        error: CreateContainerError.invalid,
        errorMessage: 'bad image',
      ),
      act: (cubit) => cubit.imageChanged('alpine'),
      expect: () => const [
        CreateContainerState(name: 'alpha', image: 'alpine'),
      ],
    );

    blocTest<CreateContainerCubit, CreateContainerState>(
      'ignores a submission with an invalid name',
      build: buildCubit,
      seed: () => const CreateContainerState(name: '-bad'),
      act: (cubit) => cubit.submit(),
      expect: () => const <CreateContainerState>[],
      verify: (_) {
        verifyNever(
          () => containersRepository.createContainer(
            name: any(named: 'name'),
            image: any(named: 'image'),
            memory: any(named: 'memory'),
          ),
        );
      },
    );

    blocTest<CreateContainerCubit, CreateContainerState>(
      'creates the container with the server default image',
      build: buildCubit,
      seed: () => const CreateContainerState(name: ' alpha ', image: '  '),
      act: (cubit) => cubit.submit(),
      expect: () => [
        const CreateContainerState(
          name: ' alpha ',
          image: '  ',
          status: CreateContainerStatus.inProgress,
        ),
        CreateContainerState(
          name: ' alpha ',
          image: '  ',
          status: CreateContainerStatus.success,
          container: created,
        ),
      ],
      verify: (_) {
        verify(() => containersRepository.createContainer(name: 'alpha'))
            .called(1);
      },
    );

    blocTest<CreateContainerCubit, CreateContainerState>(
      'creates the container with the given image',
      build: buildCubit,
      seed: () => const CreateContainerState(name: 'alpha', image: ' alpine '),
      act: (cubit) => cubit.submit(),
      verify: (_) {
        verify(
          () => containersRepository.createContainer(
            name: 'alpha',
            image: 'alpine',
          ),
        ).called(1);
      },
    );

    blocTest<CreateContainerCubit, CreateContainerState>(
      'updates the memory',
      build: buildCubit,
      act: (cubit) => cubit.memoryChanged('2g'),
      expect: () => const [CreateContainerState(memory: '2g')],
    );

    blocTest<CreateContainerCubit, CreateContainerState>(
      'creates the container with the given memory',
      build: buildCubit,
      seed: () => const CreateContainerState(name: 'alpha', memory: '2 GB'),
      act: (cubit) => cubit.submit(),
      verify: (_) {
        verify(
          () => containersRepository.createContainer(
            name: 'alpha',
            memory: 2 * MemorySize.gb,
          ),
        ).called(1);
      },
    );

    blocTest<CreateContainerCubit, CreateContainerState>(
      'ignores a submission with an invalid memory',
      build: buildCubit,
      seed: () => const CreateContainerState(name: 'alpha', memory: 'lots'),
      act: (cubit) => cubit.submit(),
      expect: () => const <CreateContainerState>[],
    );

    group('loadMemoryLimits', () {
      const limits = MemoryLimits(
        defaultMemory: MemorySize.gb,
        min: 6 * MemorySize.mb,
        max: 4 * MemorySize.gb,
      );

      blocTest<CreateContainerCubit, CreateContainerState>(
        'stores the limits and fills in the default',
        setUp: () =>
            when(() => containersRepository.memoryLimits())
                .thenAnswer((_) async => limits),
        build: buildCubit,
        act: (cubit) => cubit.loadMemoryLimits(),
        expect: () => const [
          CreateContainerState(memory: '1 GB', memoryLimits: limits),
        ],
      );

      blocTest<CreateContainerCubit, CreateContainerState>(
        'keeps a value typed already',
        setUp: () =>
            when(() => containersRepository.memoryLimits())
                .thenAnswer((_) async => limits),
        build: buildCubit,
        seed: () => const CreateContainerState(memory: '3g'),
        act: (cubit) => cubit.loadMemoryLimits(),
        expect: () => const [
          CreateContainerState(memory: '3g', memoryLimits: limits),
        ],
      );

      for (final status in [
        CreateContainerStatus.inProgress,
        CreateContainerStatus.failure,
      ]) {
        blocTest<CreateContainerCubit, CreateContainerState>(
          'leaves a blank field blank once submitted ($status)',
          setUp: () =>
              when(() => containersRepository.memoryLimits())
                  .thenAnswer((_) async => limits),
          build: buildCubit,
          seed: () => CreateContainerState(status: status),
          act: (cubit) => cubit.loadMemoryLimits(),
          expect: () => [
            CreateContainerState(status: status, memoryLimits: limits),
          ],
        );
      }

      blocTest<CreateContainerCubit, CreateContainerState>(
        'leaves the field blank without a default',
        setUp: () => when(
          () => containersRepository.memoryLimits(),
        ).thenAnswer((_) async => const MemoryLimits(defaultMemory: 0, min: 1)),
        build: buildCubit,
        act: (cubit) => cubit.loadMemoryLimits(),
        expect: () => const [
          CreateContainerState(
            memoryLimits: MemoryLimits(defaultMemory: 0, min: 1),
          ),
        ],
      );

      blocTest<CreateContainerCubit, CreateContainerState>(
        'keeps the fallback limits when loading fails',
        setUp: () =>
            when(() => containersRepository.memoryLimits())
                .thenThrow(const ContainersNetworkFailure('e')),
        build: buildCubit,
        act: (cubit) => cubit.loadMemoryLimits(),
        expect: () => const <CreateContainerState>[],
        errors: () => [isA<ContainersNetworkFailure>()],
      );

      test('emits nothing once closed', () async {
        final completer = Completer<MemoryLimits>();
        when(() => containersRepository.memoryLimits())
            .thenAnswer((_) => completer.future);
        final cubit = buildCubit();

        final loading = cubit.loadMemoryLimits();
        await cubit.close();
        completer.complete(limits);

        await expectLater(loading, completes);
        expect(cubit.state, const CreateContainerState());
      });

      test('reports nothing once closed', () async {
        final completer = Completer<MemoryLimits>();
        when(() => containersRepository.memoryLimits())
            .thenAnswer((_) => completer.future);
        final cubit = buildCubit();

        final loading = cubit.loadMemoryLimits();
        await cubit.close();
        completer.completeError(const ContainersNetworkFailure('e'));

        await expectLater(loading, completes);
      });
    });

    test('emits nothing once closed while creating', () async {
      final completer = Completer<Container>();
      when(
        () => containersRepository.createContainer(
          name: any(named: 'name'),
          image: any(named: 'image'),
          memory: any(named: 'memory'),
        ),
      ).thenAnswer((_) => completer.future);
      final cubit = buildCubit()..nameChanged('alpha');

      final submission = cubit.submit();
      await cubit.close();
      completer.complete(created);

      await expectLater(submission, completes);
      expect(cubit.state.status, CreateContainerStatus.inProgress);
    });

    test('reports nothing once closed while a creation fails', () async {
      final completer = Completer<Container>();
      when(
        () => containersRepository.createContainer(
          name: any(named: 'name'),
          image: any(named: 'image'),
          memory: any(named: 'memory'),
        ),
      ).thenAnswer((_) => completer.future);
      final cubit = buildCubit()..nameChanged('alpha');

      final submission = cubit.submit();
      await cubit.close();
      completer.completeError(const ContainersNetworkFailure('e'));

      await expectLater(submission, completes);
      expect(cubit.state.status, CreateContainerStatus.inProgress);
    });

    for (final (failure, error, message) in [
      (
        const ContainerNameConflictFailure('e'),
        CreateContainerError.conflict,
        null,
      ),
      (
        const InvalidContainerFailure('e', message: 'invalid image'),
        CreateContainerError.invalid,
        'invalid image',
      ),
      (const InvalidContainerFailure('e'), CreateContainerError.invalid, null),
      (
        const ContainerImageFailure('e', notFound: true, message: 'no image'),
        CreateContainerError.imageNotFound,
        'no image',
      ),
      (
        const ContainerImageFailure('e', notFound: false),
        CreateContainerError.imagePull,
        null,
      ),
      (const ContainersNetworkFailure('e'), CreateContainerError.network, null),
      (
        const ContainersUnauthorizedFailure('e'),
        CreateContainerError.unauthorized,
        null,
      ),
      (const ContainerNotFoundFailure('e'), CreateContainerError.unknown, null),
      (const ContainersUnknownFailure('e'), CreateContainerError.unknown, null),
    ]) {
      blocTest<CreateContainerCubit, CreateContainerState>(
        'fails with $error on $failure',
        setUp: () {
          when(
            () => containersRepository.createContainer(
              name: any(named: 'name'),
              image: any(named: 'image'),
            ),
          ).thenThrow(failure);
        },
        build: buildCubit,
        seed: () => filled,
        act: (cubit) => cubit.submit(),
        expect: () => [
          filled.copyWith(status: CreateContainerStatus.inProgress),
          filled.copyWith(
            status: CreateContainerStatus.failure,
            error: () => error,
            errorMessage: () => message,
          ),
        ],
        errors: () => [failure],
      );
    }
  });

  group('CreateContainerState', () {
    test('isNameValid follows the server rules', () {
      for (final name in ['ab', 'a1', 'my-box_1.0', ' ab ', 'a' * 63]) {
        expect(
          CreateContainerState(name: name).isNameValid,
          isTrue,
          reason: name,
        );
      }
      for (final name in ['', 'a', '-ab', '_ab', 'a b', 'a/b', 'a' * 64]) {
        expect(
          CreateContainerState(name: name).isNameValid,
          isFalse,
          reason: name,
        );
      }
    });

    test('memoryError ignores a blank memory', () {
      expect(const CreateContainerState().memoryError, isNull);
      expect(const CreateContainerState(memory: '  ').memoryError, isNull);
      expect(
        const CreateContainerState(memory: '1k').memoryError,
        MemoryInputError.tooSmall,
      );
      expect(
        const CreateContainerState(name: 'ab', memory: '1k').canSubmit,
        isFalse,
      );
      expect(
        const CreateContainerState(name: 'ab', memory: '1g').canSubmit,
        isTrue,
      );
    });

    test('canSubmit requires a valid name and no pending submission', () {
      expect(const CreateContainerState().canSubmit, isFalse);
      expect(const CreateContainerState(name: 'ab').canSubmit, isTrue);
      expect(
        const CreateContainerState(
          name: 'ab',
          status: CreateContainerStatus.inProgress,
        ).canSubmit,
        isFalse,
      );
      expect(
        const CreateContainerState(
          name: 'ab',
          status: CreateContainerStatus.success,
        ).canSubmit,
        isFalse,
      );
    });
  });
}
