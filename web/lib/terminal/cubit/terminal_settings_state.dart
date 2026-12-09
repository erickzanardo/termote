part of 'terminal_settings_cubit.dart';

final class TerminalSettingsState extends Equatable {
  const new({this.optionAsMeta = false});

  /// Whether Option acts as Meta on macOS instead of composing characters.
  final bool optionAsMeta;

  @override
  List<Object?> get props => [optionAsMeta];
}
