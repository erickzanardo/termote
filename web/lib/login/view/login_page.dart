import 'package:material_ui/material_ui.dart';
import 'package:termote/l10n/l10n.dart';

class LoginPage extends StatelessWidget {
  const new({super.key});

  static const path = '/login';

  @override
  Widget build(BuildContext context) {
    return Scaffold(appBar: AppBar(title: Text(context.l10n.loginPageTitle)));
  }
}
