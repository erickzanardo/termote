import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:termote/terminal/terminal.dart';

import '../../helpers/helpers.dart';

void main() {
  group('LeaveTerminalDialog', () {
    late Future<bool?> result;

    Future<void> showLeaveDialog(WidgetTester tester) async {
      await tester.pumpApp(const SizedBox());
      result = showDialog<bool>(
        context: tester.element(find.byType(SizedBox)),
        builder: (_) => const LeaveTerminalDialog(),
      );
      await tester.pumpAndSettle();
    }

    Finder stayButton() =>
        find.byKey(const Key('leaveTerminalDialog_stay_button'));

    testWidgets('explains what leaving ends', (tester) async {
      await showLeaveDialog(tester);

      expect(find.text('Leave terminal?'), findsOneWidget);
      expect(
        find.text(
          'Your shell session will end and anything running in it will '
          'stop. Files in the container are kept.',
        ),
        findsOneWidget,
      );
      expect(find.text('Stay'), findsOneWidget);
      expect(find.text('Leave'), findsOneWidget);
    });

    testWidgets('starts with the focus on Stay', (tester) async {
      await showLeaveDialog(tester);

      final focused = FocusManager.instance.primaryFocus!.context!;
      expect(
        find.ancestor(
          of: find.byWidget(focused.widget),
          matching: stayButton(),
        ),
        findsOneWidget,
      );
    });

    testWidgets('stays when Enter is pressed', (tester) async {
      await showLeaveDialog(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(await result, isFalse);
    });

    testWidgets('stays when Stay is tapped', (tester) async {
      await showLeaveDialog(tester);

      await tester.tap(stayButton());
      await tester.pumpAndSettle();

      expect(await result, isFalse);
    });

    testWidgets('leaves when Leave is tapped', (tester) async {
      await showLeaveDialog(tester);

      await tester.tap(
        find.byKey(const Key('leaveTerminalDialog_leave_button')),
      );
      await tester.pumpAndSettle();

      expect(await result, isTrue);
    });
  });
}
