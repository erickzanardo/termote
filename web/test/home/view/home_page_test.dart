import 'package:flutter_test/flutter_test.dart';
import 'package:termote/app/app.dart';
import 'package:termote/home/home.dart';

import '../../helpers/helpers.dart';

void main() {
  group('HomePage', () {
    testWidgets('renders title', (tester) async {
      await tester.pumpApp(const HomePage());
      expect(find.text('Containers'), findsOneWidget);
    });

    testWidgets('renders a logout button', (tester) async {
      await tester.pumpApp(const HomePage());
      expect(find.byType(LogoutButton), findsOneWidget);
    });
  });
}
