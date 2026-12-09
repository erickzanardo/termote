import 'package:flutter_test/flutter_test.dart';
import 'package:termote/app/app.dart';
import 'package:termote/home/home.dart';
import 'package:termote/login/login.dart';

void main() {
  group('App', () {
    testWidgets('renders HomePage by default', (tester) async {
      await tester.pumpWidget(const App());
      await tester.pumpAndSettle();
      expect(find.byType(HomePage), findsOneWidget);
    });

    testWidgets('uses the provided router', (tester) async {
      final router = createAppRouter(initialLocation: LoginPage.path);
      addTearDown(router.dispose);
      await tester.pumpWidget(App(router: router));
      await tester.pumpAndSettle();
      expect(find.byType(LoginPage), findsOneWidget);
    });
  });
}
