import 'package:bloc_test/bloc_test.dart';
import 'package:containers_repository/containers_repository.dart';
import 'package:termote/home/home.dart';

class MockContainersBloc extends MockBloc<ContainersEvent, ContainersState>
    implements ContainersBloc;

class MockCreateContainerCubit extends MockCubit<CreateContainerState>
    implements CreateContainerCubit;

/// A container to render in tests.
Container testContainer({
  String id = 'a1',
  String name = 'alpha',
  ContainerStatus status = ContainerStatus.running,
}) => Container(
  id: id,
  name: name,
  image: 'ubuntu:24.04',
  status: status,
  createdAt: DateTime(2026, 12, 9, 12),
);
