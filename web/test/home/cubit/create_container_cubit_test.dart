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

    test('emits nothing once closed while creating', () async {
      final completer = Completer<Container>();
      when(
        () => containersRepository.createContainer(
          name: any(named: 'name'),
          image: any(named: 'image'),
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
