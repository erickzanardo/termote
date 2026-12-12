import 'package:bloc_test/bloc_test.dart';
import 'package:containers_repository/containers_repository.dart';
import 'package:mocktail/mocktail.dart';
import 'package:termote/home/home.dart';
import 'package:termote/terminal/terminal.dart';

class MockContainersBloc extends MockBloc<ContainersEvent, ContainersState>
    implements ContainersBloc;

class MockCreateContainerCubit extends MockCubit<CreateContainerState>
    implements CreateContainerCubit;

class MockChangeMemoryCubit extends MockCubit<ChangeMemoryState>
    implements ChangeMemoryCubit;

/// A container to render in tests.
Container testContainer({
  String id = 'a1',
  String name = 'alpha',
  ContainerStatus status = ContainerStatus.running,
  int memory = 0,
}) => Container(
  id: id,
  name: name,
  image: 'ubuntu:24.04',
  status: status,
  createdAt: DateTime(2026, 12, 9, 12),
  memory: memory,
);

class MockTerminalBloc extends MockBloc<TerminalEvent, TerminalState>
    implements TerminalBloc;

class MockTerminalSettingsCubit extends MockCubit<TerminalSettingsState>
    implements TerminalSettingsCubit;

class MockTileLayoutCubit extends MockCubit<TileLayoutState>
    implements TileLayoutCubit;

class MockBeforeUnloadPrompt extends Mock implements BeforeUnloadPrompt;

class MockCloneContainerCubit extends MockCubit<CloneContainerState>
    implements CloneContainerCubit;
