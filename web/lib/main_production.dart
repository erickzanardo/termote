import 'package:authentication_repository/authentication_repository.dart';
import 'package:containers_repository/containers_repository.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:terminal_repository/terminal_repository.dart';
import 'package:termote/app/app.dart';
import 'package:termote/bootstrap.dart';
import 'package:termote_api_client/termote_api_client.dart';

Future<void> main() async {
  await bootstrap(() {
    final apiClient = TermoteApiClient(httpClient: http.Client());
    return App(
      authenticationRepository: AuthenticationRepository(apiClient: apiClient),
      containersRepository: ContainersRepository(apiClient: apiClient),
      terminalRepository: TerminalRepository(
        client: TerminalSocketClient(apiClient: apiClient),
      ),
      preferences: SharedPreferencesAsync(),
    );
  });
}
