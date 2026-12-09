import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:termote/app/app.dart';

import '../../helpers/helpers.dart';

void main() {
  group('LogoutButton', () {
    testWidgets('requests a logout when pressed', (tester) async {
      final appBloc = MockAppBloc();
      when(() => appBloc.state).thenReturn(const AppState());
      await tester.pumpApp(const LogoutButton(), appBloc: appBloc);

      await tester.tap(find.byType(LogoutButton));

      verify(() => appBloc.add(const AppLogoutRequested())).called(1);
    });
  });
}
