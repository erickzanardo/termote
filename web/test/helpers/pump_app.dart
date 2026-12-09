import 'package:authentication_repository/authentication_repository.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:termote/app/app.dart';
import 'package:termote/l10n/l10n.dart';

class MockAuthenticationRepository extends Mock
    implements AuthenticationRepository;

class MockAppBloc extends MockBloc<AppEvent, AppState> implements AppBloc;

extension PumpApp on WidgetTester {
  Future<void> pumpApp(
    Widget widget, {
    AuthenticationRepository? authenticationRepository,
    AppBloc? appBloc,
  }) {
    return pumpWidget(
      RepositoryProvider.value(
        value: authenticationRepository ?? MockAuthenticationRepository(),
        child: BlocProvider.value(
          value: appBloc ?? _defaultAppBloc(),
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: widget,
          ),
        ),
      ),
    );
  }
}

AppBloc _defaultAppBloc() {
  final appBloc = MockAppBloc();
  when(() => appBloc.state).thenReturn(const AppState());
  return appBloc;
}
