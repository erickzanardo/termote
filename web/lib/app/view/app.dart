import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:termote/app/router/app_router.dart';
import 'package:termote/app/theme/app_theme.dart';
import 'package:termote/l10n/l10n.dart';

class App extends StatefulWidget {
  const new({super.key, this.router});

  /// Router used by the app. Defaults to [createAppRouter].
  final GoRouter? router;

  @override
  State<App> createState() => _AppState();
}

class _AppState extends State<App> {
  late final GoRouter _router = widget.router ?? createAppRouter();

  @override
  void dispose() {
    if (widget.router == null) _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      onGenerateTitle: (context) => context.l10n.appTitle,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: _router,
    );
  }
}
