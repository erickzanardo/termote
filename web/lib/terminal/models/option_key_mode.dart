/// What the Option keys do on macOS.
///
/// Alt is always Meta on Linux and Windows, whatever the mode.
enum OptionKeyMode {
  /// Both Option keys compose characters, as in Terminal.app.
  compose,

  /// Left Option is Meta; right Option still composes characters, for layouts
  /// that need it to type `@ [ ] { } | \ ~`.
  leftMeta,

  /// Both Option keys are Meta.
  bothMeta,
}
