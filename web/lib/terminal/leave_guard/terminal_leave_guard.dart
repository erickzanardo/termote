import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:termote/terminal/leave_guard/before_unload_prompt.dart';
import 'package:termote/terminal/leave_guard/leave_terminal_dialog.dart';

/// Asks before leaving the terminal page while a shell is connected, since
/// leaving ends it.
///
/// The terminal page reports its shells with [setConnected]. Navigation away
/// from the page, by its back arrow, the browser's back button or a
/// redirect, asks through [confirmLeave] from the route's `GoRoute.onExit`.
/// Closing or reloading the tab is guarded by the browser's own prompt,
/// through [BeforeUnloadPrompt], while a shell is connected.
class TerminalLeaveGuard {
  new({BeforeUnloadPrompt? beforeUnloadPrompt})
    : _beforeUnloadPrompt = beforeUnloadPrompt ?? BeforeUnloadPrompt();

  final BeforeUnloadPrompt _beforeUnloadPrompt;

  /// The owners with at least one connected shell.
  final _connected = <Object>{};

  /// The pending answer of the dialog, so a second request does not open
  /// another one.
  Future<bool>? _pending;

  /// Whether the user already agreed to the next exit, see [leave].
  bool _leaveConfirmed = false;

  /// Whether leaving would end a connected shell.
  bool get hasConnectedShell => _connected.isNotEmpty;

  /// Records whether [owner] has a connected shell. An owner must report
  /// `false` once it is disposed.
  void setConnected(Object owner, {required bool connected}) {
    if (connected) {
      _connected.add(owner);
    } else {
      _connected.remove(owner);
    }
    if (hasConnectedShell) {
      _beforeUnloadPrompt.enable();
    } else {
      _leaveConfirmed = false;
      _beforeUnloadPrompt.disable();
    }
  }

  /// Whether the user may leave the terminal page: `true` right away when no
  /// shell is connected, or else their answer to a [LeaveTerminalDialog].
  Future<bool> confirmLeave(BuildContext context) {
    if (_leaveConfirmed) {
      _leaveConfirmed = false;
      return SynchronousFuture(true);
    }
    if (!hasConnectedShell) return SynchronousFuture(true);
    return _pending ??=
        showDialog<bool>(
          context: context,
          builder: (_) => const LeaveTerminalDialog(),
        ).then((leave) {
          _pending = null;
          return leave ?? false;
        });
  }

  /// Calls [navigate] once the user agrees to leave, without asking again
  /// when it reaches [confirmLeave].
  ///
  /// Asking before navigating keeps the browser history untouched on Stay.
  Future<void> leave(BuildContext context, VoidCallback navigate) async {
    if (!await confirmLeave(context) || !context.mounted) return;
    _leaveConfirmed = hasConnectedShell;
    navigate();
  }
}
