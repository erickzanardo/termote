import 'package:material_ui/material_ui.dart';
import 'package:termote/l10n/l10n.dart';

/// Asks whether to leave the terminal page and end its shell. Pops `true`
/// to leave; Stay, Esc and a tap outside pop `false` or nothing.
///
/// The focus starts on Stay.
class LeaveTerminalDialog extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.terminalLeaveDialogTitle),
      content: Text(l10n.terminalLeaveDialogMessage),
      actions: [
        TextButton(
          key: const Key('leaveTerminalDialog_leave_button'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.terminalLeaveDialogLeaveButton),
        ),
        FilledButton(
          key: const Key('leaveTerminalDialog_stay_button'),
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.terminalLeaveDialogStayButton),
        ),
      ],
    );
  }
}
