import 'package:material_ui/material_ui.dart';
import 'package:termote/app/widgets/logout_button.dart';
import 'package:termote/l10n/l10n.dart';

class HomePage extends StatelessWidget {
  const new({super.key});

  static const path = '/';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.homePageTitle),
        actions: const [LogoutButton()],
      ),
    );
  }
}
