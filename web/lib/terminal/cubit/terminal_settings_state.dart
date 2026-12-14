part of 'terminal_settings_cubit.dart';

final class TerminalSettingsState extends Equatable {
  const new({this.optionKeyMode = OptionKeyMode.compose});

  /// What the Option keys do on macOS.
  final OptionKeyMode optionKeyMode;

  @override
  List<Object?> get props => [optionKeyMode];
}
