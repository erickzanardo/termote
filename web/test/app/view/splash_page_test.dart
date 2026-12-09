import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:termote/app/app.dart';

import '../../helpers/helpers.dart';

void main() {
  group('SplashPage', () {
    testWidgets('renders a progress indicator', (tester) async {
      await tester.pumpApp(const SplashPage());
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });
  });
}
