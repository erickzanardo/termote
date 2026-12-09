import 'package:flutter_test/flutter_test.dart';
import 'package:termote/terminal/terminal.dart';

import '../../helpers/helpers.dart';

void main() {
  group('TerminalPage', () {
    testWidgets('renders title with container id', (tester) async {
      await tester.pumpApp(const TerminalPage(containerId: 'abc123'));
      expect(find.text('Terminal: abc123'), findsOneWidget);
    });

    test('location builds the terminal path', () {
      expect(
        TerminalPage.location('abc123'),
        equals('/containers/abc123/terminal'),
      );
    });
  });
}
