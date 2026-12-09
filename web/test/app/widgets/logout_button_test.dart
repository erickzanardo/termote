import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:termote/app/app.dart';

import '../../helpers/helpers.dart';

void main() {
  group('LogoutButton', () {
    late MockAppBloc appBloc;

    setUp(() {
      appBloc = MockAppBloc();
      when(() => appBloc.state).thenReturn(const AppState());
    });

    Future<void> pumpButton(WidgetTester tester) =>
        tester.pumpApp(const Scaffold(body: LogoutButton()), appBloc: appBloc);

    testWidgets('requests a logout when pressed', (tester) async {
      await pumpButton(tester);

      await tester.tap(find.byType(LogoutButton));

      verify(() => appBloc.add(const AppLogoutRequested())).called(1);
    });

    testWidgets('tells the user when the logout fails', (tester) async {
      final states = StreamController<AppState>();
      addTearDown(states.close);
      whenListen(appBloc, states.stream, initialState: const AppState());
      await pumpButton(tester);

      states.add(const AppState(logoutFailed: true));
      await tester.pump();

      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.text('Could not log out. Please try again.'), findsOneWidget);
    });
  });
}
