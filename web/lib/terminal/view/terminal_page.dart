import 'package:material_ui/material_ui.dart';
import 'package:termote/l10n/l10n.dart';

class TerminalPage extends StatelessWidget {
  const new({required this.containerId, super.key});

  /// Path relative to the home route: `/containers/:id/terminal`.
  static const path = 'containers/:id/terminal';

  /// Location of the terminal page for the container with [containerId].
  static String location(String containerId) =>
      '/containers/$containerId/terminal';

  final String containerId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.terminalPageTitle(containerId))),
    );
  }
}
