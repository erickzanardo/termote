import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Asks the browser to confirm before the tab is closed or reloaded.
///
/// Browsers show their own "Leave site?" prompt; the text can't be changed.
class BeforeUnloadPrompt {
  JSFunction? _listener;

  /// Shows the browser's leave prompt when the tab is closed or reloaded.
  void enable() {
    if (_listener != null) return;
    final listener = (web.BeforeUnloadEvent event) {
      // Older browsers only prompt when returnValue is set too.
      event
        ..preventDefault()
        ..returnValue = '';
    }.toJS;
    web.window.addEventListener('beforeunload', listener);
    _listener = listener;
  }

  /// Stops showing the browser's leave prompt.
  void disable() {
    final listener = _listener;
    if (listener == null) return;
    web.window.removeEventListener('beforeunload', listener);
    _listener = null;
  }
}
