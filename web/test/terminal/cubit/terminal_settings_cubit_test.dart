import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:termote/terminal/terminal.dart';

import '../../helpers/helpers.dart';

void main() {
  const key = TerminalSettingsCubit.optionAsMetaKey;

  group('TerminalSettingsCubit', () {
    late SharedPreferencesAsync preferences;

    setUp(() {
      preferences = MockSharedPreferencesAsync();
      when(() => preferences.getBool(key)).thenAnswer((_) async => null);
      when(() => preferences.setBool(key, any())).thenAnswer((_) async {});
    });

    TerminalSettingsCubit buildCubit() =>
        TerminalSettingsCubit(preferences: preferences);

    test('initial state has Option composing characters', () {
      expect(buildCubit().state, equals(const TerminalSettingsState()));
    });

    group('load', () {
      blocTest<TerminalSettingsCubit, TerminalSettingsState>(
        'emits the saved setting',
        setUp: () {
          when(() => preferences.getBool(key)).thenAnswer((_) async => true);
        },
        build: buildCubit,
        act: (cubit) => cubit.load(),
        expect: () => [const TerminalSettingsState(optionAsMeta: true)],
      );

      blocTest<TerminalSettingsCubit, TerminalSettingsState>(
        'keeps the default when nothing is saved',
        build: buildCubit,
        act: (cubit) => cubit.load(),
        expect: () => <TerminalSettingsState>[],
      );

      blocTest<TerminalSettingsCubit, TerminalSettingsState>(
        'keeps the default when the storage fails',
        setUp: () {
          when(() => preferences.getBool(key)).thenThrow(Exception('storage'));
        },
        build: buildCubit,
        act: (cubit) => cubit.load(),
        expect: () => <TerminalSettingsState>[],
        errors: () => [isA<Exception>()],
      );

      test('does not emit once closed', () async {
        when(() => preferences.getBool(key)).thenAnswer((_) async => true);
        final cubit = buildCubit();
        final loading = cubit.load();
        await cubit.close();
        await expectLater(loading, completes);
        expect(cubit.state, equals(const TerminalSettingsState()));
      });
    });

    group('setOptionAsMeta', () {
      blocTest<TerminalSettingsCubit, TerminalSettingsState>(
        'emits and saves the setting',
        build: buildCubit,
        act: (cubit) => cubit.setOptionAsMeta(enabled: true),
        expect: () => [const TerminalSettingsState(optionAsMeta: true)],
        verify: (_) {
          verify(() => preferences.setBool(key, true)).called(1);
        },
      );

      blocTest<TerminalSettingsCubit, TerminalSettingsState>(
        'applies the setting even when it cannot be saved',
        setUp: () {
          when(() => preferences.setBool(key, any()))
              .thenThrow(Exception('storage'));
        },
        build: buildCubit,
        act: (cubit) => cubit.setOptionAsMeta(enabled: true),
        expect: () => [const TerminalSettingsState(optionAsMeta: true)],
        errors: () => [isA<Exception>()],
      );
    });
  });
}
