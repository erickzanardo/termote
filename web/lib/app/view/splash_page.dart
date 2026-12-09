import 'package:material_ui/material_ui.dart';

/// Shown while the authentication status is still unknown.
class SplashPage extends StatelessWidget {
  const new({super.key});

  static const path = '/splash';

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}
