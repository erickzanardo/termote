import 'package:flutter_test/flutter_test.dart';
import 'package:termote/login/login.dart';

import '../../helpers/helpers.dart';

void main() {
  group('LoginPage', () {
    testWidgets('renders the title and the form', (tester) async {
      await tester.pumpApp(const LoginPage());
      expect(find.text('Login'), findsOneWidget);
      expect(find.byType(LoginForm), findsOneWidget);
    });
  });
}
