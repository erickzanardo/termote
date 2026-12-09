import 'package:authentication_repository/authentication_repository.dart';
import 'package:containers_repository/containers_repository.dart';
import 'package:http/browser_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:terminal_repository/terminal_repository.dart';
import 'package:termote/app/app.dart';
import 'package:termote/bootstrap.dart';
import 'package:termote_api_client/termote_api_client.dart';

/// Origin of the API, e.g. `http://localhost:8080`, when it is not the
/// origin the app is served from (`flutter run -d chrome`). The server must
/// allow it through `TERMOTE_DEV_CORS_ORIGIN`.
const _apiUrl = String.fromEnvironment('TERMOTE_API_URL');

Future<void> main() async {
  await bootstrap(() {
    final apiUrl = _apiUrl.isEmpty ? null : Uri.parse(_apiUrl);
    final apiClient = TermoteApiClient(
      // Sends and stores the session cookie on cross-origin requests.
      httpClient: BrowserClient()..withCredentials = true,
      baseUrl: apiUrl,
    );
    return App(
      authenticationRepository: AuthenticationRepository(apiClient: apiClient),
      containersRepository: ContainersRepository(apiClient: apiClient),
      terminalRepository: TerminalRepository(
        client: TerminalSocketClient(baseUrl: apiUrl, apiClient: apiClient),
      ),
      preferences: SharedPreferencesAsync(),
    );
  });
}
