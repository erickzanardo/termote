import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:termote/terminal/terminal.dart';

import '../../helpers/helpers.dart';

void main() {
  const key = TerminalSettingsCubit.optionKeyModeKey;
  const legacyKey = TerminalSettingsCubit.legacyOptionAsMetaKey;

  group('TerminalSettingsCubit', () {
    late SharedPreferencesAsync preferences;

    setUp(() {
      preferences = MockSharedPreferencesAsync();
      when(() => preferences.getString(key)).thenAnswer((_) async => null);
      when(() => preferences.getBool(legacyKey)).thenAnswer((_) async => null);
      when(() => preferences.setString(key, any())).thenAnswer((_) async {});
      when(() => preferences.remove(legacyKey)).thenAnswer((_) async {});
    });

    TerminalSettingsCubit buildCubit() =>
        TerminalSettingsCubit(preferences: preferences);

    test('initial state has Option composing characters', () {
      expect(buildCubit().state.optionKeyMode, equals(OptionKeyMode.compose));
    });

    group('load', () {
      for (final mode in OptionKeyMode.values) {
        blocTest<TerminalSettingsCubit, TerminalSettingsState>(
          'emits the saved ${mode.name} mode',
          setUp: () {
            when(() => preferences.getString(key))
                .thenAnswer((_) async => mode.name);
          },
          build: buildCubit,
          seed: () => const TerminalSettingsState(
            optionKeyMode: OptionKeyMode.leftMeta,
          ),
          act: (cubit) => cubit.load(),
          expect: () => [
            if (mode != OptionKeyMode.leftMeta)
              TerminalSettingsState(optionKeyMode: mode),
          ],
          verify: (_) {
            verifyNever(() => preferences.getBool(legacyKey));
          },
        );
      }

      blocTest<TerminalSettingsCubit, TerminalSettingsState>(
        'falls back to composing for an unknown saved mode',
        setUp: () {
          when(() => preferences.getString(key))
              .thenAnswer((_) async => 'rightMeta');
        },
        build: buildCubit,
        seed: () =>
            const TerminalSettingsState(optionKeyMode: OptionKeyMode.bothMeta),
        act: (cubit) => cubit.load(),
        expect: () => [const TerminalSettingsState()],
      );

      blocTest<TerminalSettingsCubit, TerminalSettingsState>(
        'keeps the default when nothing is saved',
        build: buildCubit,
        act: (cubit) => cubit.load(),
        expect: () => <TerminalSettingsState>[],
        verify: (_) {
          verifyNever(() => preferences.setString(any(), any()));
          verifyNever(() => preferences.remove(any()));
        },
      );

      for (final (optionAsMeta, mode) in [
        (true, OptionKeyMode.bothMeta),
        (false, OptionKeyMode.compose),
      ]) {
        blocTest<TerminalSettingsCubit, TerminalSettingsState>(
          'migrates Use Option as Meta $optionAsMeta to ${mode.name}',
          setUp: () {
            when(() => preferences.getBool(legacyKey))
                .thenAnswer((_) async => optionAsMeta);
          },
          build: buildCubit,
          seed: () => const TerminalSettingsState(
            optionKeyMode: OptionKeyMode.leftMeta,
          ),
          act: (cubit) => cubit.load(),
          expect: () => [TerminalSettingsState(optionKeyMode: mode)],
          verify: (_) {
            verifyInOrder([
              () => preferences.setString(key, mode.name),
              () => preferences.remove(legacyKey),
            ]);
          },
        );
      }

      blocTest<TerminalSettingsCubit, TerminalSettingsState>(
        'keeps the migrated mode when it cannot be saved',
        setUp: () {
          when(() => preferences.getBool(legacyKey))
              .thenAnswer((_) async => true);
          when(() => preferences.setString(key, any()))
              .thenThrow(Exception('storage'));
        },
        build: buildCubit,
        act: (cubit) => cubit.load(),
        expect: () => [
          const TerminalSettingsState(optionKeyMode: OptionKeyMode.bothMeta),
        ],
        errors: () => [isA<Exception>()],
        verify: (_) {
          verifyNever(() => preferences.remove(any()));
        },
      );

      blocTest<TerminalSettingsCubit, TerminalSettingsState>(
        'keeps the default when the storage fails',
        setUp: () {
          when(() => preferences.getString(key))
              .thenThrow(Exception('storage'));
        },
        build: buildCubit,
        act: (cubit) => cubit.load(),
        expect: () => <TerminalSettingsState>[],
        errors: () => [isA<Exception>()],
      );

      test('does not emit once closed', () async {
        when(() => preferences.getString(key))
            .thenAnswer((_) async => OptionKeyMode.bothMeta.name);
        final cubit = buildCubit();
        final loading = cubit.load();
        await cubit.close();
        await expectLater(loading, completes);
        expect(cubit.state, equals(const TerminalSettingsState()));
      });

      test('still migrates once closed', () async {
        when(() => preferences.getBool(legacyKey))
            .thenAnswer((_) async => true);
        final cubit = buildCubit();
        final loading = cubit.load();
        await cubit.close();
        await expectLater(loading, completes);
        expect(cubit.state, equals(const TerminalSettingsState()));
        verify(() => preferences.setString(key, OptionKeyMode.bothMeta.name))
            .called(1);
        verify(() => preferences.remove(legacyKey)).called(1);
      });
    });

    group('setOptionKeyMode', () {
      blocTest<TerminalSettingsCubit, TerminalSettingsState>(
        'emits and saves the mode',
        build: buildCubit,
        act: (cubit) => cubit.setOptionKeyMode(OptionKeyMode.leftMeta),
        expect: () => [
          const TerminalSettingsState(optionKeyMode: OptionKeyMode.leftMeta),
        ],
        verify: (_) {
          verify(() => preferences.setString(key, 'leftMeta')).called(1);
        },
      );

      blocTest<TerminalSettingsCubit, TerminalSettingsState>(
        'applies the mode even when it cannot be saved',
        setUp: () {
          when(() => preferences.setString(key, any()))
              .thenThrow(Exception('storage'));
        },
        build: buildCubit,
        act: (cubit) => cubit.setOptionKeyMode(OptionKeyMode.bothMeta),
        expect: () => [
          const TerminalSettingsState(optionKeyMode: OptionKeyMode.bothMeta),
        ],
        errors: () => [isA<Exception>()],
      );
    });
  });
}
