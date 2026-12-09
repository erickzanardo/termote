import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'terminal_settings_state.dart';

/// The user's terminal settings, kept in the browser's local storage.
class TerminalSettingsCubit extends Cubit<TerminalSettingsState> {
  new({required this._preferences}) : super(const TerminalSettingsState());

  /// Key of the [TerminalSettingsState.optionAsMeta] setting.
  static const optionAsMetaKey = 'terminal.optionAsMeta';

  final SharedPreferencesAsync _preferences;

  /// Loads the saved settings.
  Future<void> load() async {
    try {
      final optionAsMeta = await _preferences.getBool(optionAsMetaKey);
      if (isClosed || optionAsMeta == null) return;
      emit(TerminalSettingsState(optionAsMeta: optionAsMeta));
    } on Exception catch (error, stackTrace) {
      addError(error, stackTrace);
    }
  }

  /// Sets whether Option acts as Meta on macOS, and saves it.
  ///
  /// The setting applies right away, even when it cannot be saved.
  Future<void> setOptionAsMeta({required bool enabled}) async {
    emit(TerminalSettingsState(optionAsMeta: enabled));
    try {
      await _preferences.setBool(optionAsMetaKey, enabled);
    } on Exception catch (error, stackTrace) {
      addError(error, stackTrace);
    }
  }
}
