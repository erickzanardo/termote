import 'package:flutter_test/flutter_test.dart';
import 'package:termote/app/app.dart';
import 'package:termote/home/home.dart';
import 'package:termote/login/login.dart';
import 'package:termote/terminal/terminal.dart';

void main() {
  group('createAppRouter', () {
    Future<void> pumpAt(WidgetTester tester, String location) async {
      final router = createAppRouter(initialLocation: location);
      addTearDown(router.dispose);
      await tester.pumpWidget(App(router: router));
      await tester.pumpAndSettle();
    }

    testWidgets('/ renders HomePage', (tester) async {
      await pumpAt(tester, HomePage.path);
      expect(find.byType(HomePage), findsOneWidget);
    });

    testWidgets('/login renders LoginPage', (tester) async {
      await pumpAt(tester, LoginPage.path);
      expect(find.byType(LoginPage), findsOneWidget);
    });

    testWidgets('/containers/:id/terminal renders TerminalPage', (
      tester,
    ) async {
      await pumpAt(tester, TerminalPage.location('abc123'));
      final page = tester.widget<TerminalPage>(find.byType(TerminalPage));
      expect(page.containerId, equals('abc123'));
    });
  });
}
