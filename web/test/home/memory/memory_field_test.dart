import 'package:containers_repository/containers_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Container;
import 'package:termote/home/home.dart';

import '../../helpers/helpers.dart';

void main() {
  group('MemoryField', () {
    const limits = MemoryLimits(
      defaultMemory: MemorySize.gb,
      min: 6 * MemorySize.mb,
      max: 2 * MemorySize.gb,
    );
    const textField = Key('memoryField_textField');

    late List<String> changes;
    late List<String> submissions;

    setUp(() {
      changes = [];
      submissions = [];
    });

    Future<void> pumpField(
      WidgetTester tester, {
      String value = '',
      MemoryLimits limits = limits,
      MemoryInputError? error,
      bool enabled = true,
    }) {
      return tester.pumpApp(
        Scaffold(
          body: MemoryField(
            value: value,
            limits: limits,
            error: error,
            enabled: enabled,
            helperText: 'helper',
            onChanged: changes.add,
            onSubmitted: submissions.add,
          ),
        ),
      );
    }

    testWidgets('shows the value, label and helper', (tester) async {
      await pumpField(tester, value: '1 GB');

      expect(find.text('Memory limit'), findsOneWidget);
      expect(find.text('helper'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byKey(textField)).controller!.text,
        '1 GB',
      );
    });

    testWidgets('offers the presets within the limits', (tester) async {
      await pumpField(tester, value: '1g');

      expect(find.widgetWithText(ChoiceChip, '512 MB'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, '1 GB'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, '2 GB'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, '4 GB'), findsNothing);
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '1 GB'))
            .selected,
        isTrue,
      );
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '2 GB'))
            .selected,
        isFalse,
      );
    });

    testWidgets('reports a picked preset', (tester) async {
      await pumpField(tester);

      await tester.tap(find.widgetWithText(ChoiceChip, '2 GB'));

      expect(changes, ['2 GB']);
    });

    testWidgets('reports typed values and submissions', (tester) async {
      await pumpField(tester);

      await tester.enterText(find.byKey(textField), '3g');
      await tester.testTextInput.receiveAction(TextInputAction.done);

      expect(changes, ['3g']);
      expect(submissions, ['3g']);
    });

    testWidgets('follows a value set from outside', (tester) async {
      await pumpField(tester, value: '1 GB');
      await pumpField(tester, value: '2 GB');

      final controller = tester
          .widget<TextField>(find.byKey(textField))
          .controller!;
      expect(controller.text, '2 GB');
      expect(controller.selection, const TextSelection.collapsed(offset: 4));
    });

    testWidgets('disables the field and presets', (tester) async {
      await pumpField(tester, enabled: false);

      expect(tester.widget<TextField>(find.byKey(textField)).enabled, isFalse);
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '1 GB'))
            .onSelected,
        isNull,
      );
    });

    for (final (error, text) in [
      (
        MemoryInputError.invalid,
        'Enter a size with a unit, such as 512m or 2g.',
      ),
      (MemoryInputError.tooSmall, 'The minimum is 6 MB.'),
      (MemoryInputError.tooLarge, 'The maximum is 2 GB.'),
    ]) {
      testWidgets('shows the $error error', (tester) async {
        await pumpField(tester, error: error);

        expect(find.text(text), findsOneWidget);
      });
    }
  });
}
