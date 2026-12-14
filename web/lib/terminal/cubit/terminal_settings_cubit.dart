import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:termote/terminal/models/option_key_mode.dart';

part 'terminal_settings_state.dart';

/// The user's terminal settings, kept in the browser's local storage.
class TerminalSettingsCubit extends Cubit<TerminalSettingsState> {
  new({required this._preferences}) : super(const TerminalSettingsState());

  /// Key of the [TerminalSettingsState.optionKeyMode] setting, saved as the
  /// name of the [OptionKeyMode].
  static const optionKeyModeKey = 'terminal.optionKeyMode';

  /// Key of the earlier on/off "Use Option as Meta" setting, migrated to
  /// [optionKeyModeKey] by [load].
  static const legacyOptionAsMetaKey = 'terminal.optionAsMeta';

  final SharedPreferencesAsync _preferences;

  /// Loads the saved settings.
  Future<void> load() async {
    try {
      final saved = await _preferences.getString(optionKeyModeKey);
      if (saved != null) {
        if (isClosed) return;
        final mode = OptionKeyMode.values.asNameMap()[saved];
        emit(
          TerminalSettingsState(optionKeyMode: mode ?? OptionKeyMode.compose),
        );
        return;
      }
      final optionAsMeta = await _preferences.getBool(legacyOptionAsMetaKey);
      if (optionAsMeta == null) return;
      final mode = optionAsMeta
          ? OptionKeyMode.bothMeta
          : OptionKeyMode.compose;
      if (!isClosed) emit(TerminalSettingsState(optionKeyMode: mode));
      await _preferences.setString(optionKeyModeKey, mode.name);
      await _preferences.remove(legacyOptionAsMetaKey);
    } on Exception catch (error, stackTrace) {
      addError(error, stackTrace);
    }
  }

  /// Sets what the Option keys do on macOS, and saves it.
  ///
  /// The setting applies right away, even when it cannot be saved.
  Future<void> setOptionKeyMode(OptionKeyMode mode) async {
    emit(TerminalSettingsState(optionKeyMode: mode));
    try {
      await _preferences.setString(optionKeyModeKey, mode.name);
    } on Exception catch (error, stackTrace) {
      addError(error, stackTrace);
    }
  }
}
