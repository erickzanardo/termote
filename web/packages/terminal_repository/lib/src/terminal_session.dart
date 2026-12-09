import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:terminal_repository/terminal_repository.dart';
import 'package:termote_api_client/termote_api_client.dart';

/// {@template terminal_session}
/// An interactive shell running in a container.
///
/// Hides the socket protocol: terminal I/O travels as binary frames and
/// control messages, such as `resize`, as JSON text frames.
/// {@endtemplate}
class TerminalSession {
  /// {@macro terminal_session}
  ///
  /// Takes over the given channel, which must already be connected. Use
  /// `TerminalRepository.openSession` instead of calling this directly.
  new(this._channel) {
    _subscription = _channel.stream.listen(
      _onMessage,
      onError: (_) => _finish(),
      onDone: _finish,
    );
    _output = StreamController<Uint8List>(
      onPause: _subscription.pause,
      onResume: _subscription.resume,
    );
  }

  /// Close code of a normal closure.
  static const normalClosure = 1000;

  final WebSocketChannel _channel;
  late final StreamSubscription<dynamic> _subscription;
  late final StreamController<Uint8List> _output;
  final _closed = Completer<TerminalClosure>();
  var _closing = false;

  /// The raw bytes written by the shell.
  ///
  /// Output arriving before the first listener is buffered. The stream ends
  /// when the session closes. It can be listened to once.
  ///
  /// The bytes are UTF-8, but a multi-byte character can be split across two
  /// events: decode with a chunked decoder, e.g.
  /// `const Utf8Decoder(allowMalformed: true).startChunkedConversion(sink)`,
  /// never with `utf8.decode` on each event.
  Stream<Uint8List> get output => _output.stream;

  /// Completes once the session has ended, with how it ended.
  Future<TerminalClosure> get closed => _closed.future;

  /// Whether the session has ended or is being closed.
  bool get isClosed => _closing || _closed.isCompleted;

  /// Sends [data] to the shell as if typed: either bytes (`List<int>`, e.g. a
  /// [Uint8List]) or a [String], which is sent UTF-8 encoded.
  ///
  /// Does nothing once the session is closed. Throws an [ArgumentError] for
  /// any other type of [data].
  void write(Object data) {
    final bytes = switch (data) {
      final Uint8List bytes => bytes,
      final List<int> bytes => Uint8List.fromList(bytes),
      final String text => utf8.encode(text),
      _ => throw ArgumentError.value(
        data,
        'data',
        'Expected a List<int> or a String',
      ),
    };
    if (isClosed) return;
    _channel.sink.add(bytes);
  }

  /// Tells the shell the terminal now has [cols] columns and [rows] rows.
  ///
  /// Does nothing once the session is closed.
  void resize(int cols, int rows) {
    if (isClosed) return;
    _channel.sink.add(
      jsonEncode({'type': 'resize', 'cols': cols, 'rows': rows}),
    );
  }

  /// Closes the session, which ends the shell, and completes with [closed].
  Future<TerminalClosure> close() async {
    if (!isClosed) {
      _closing = true;
      await _channel.sink.close(normalClosure);
    }
    return await closed;
  }

  void _onMessage(dynamic message) {
    if (message is Uint8List) {
      _output.add(message);
    } else if (message is List<int>) {
      _output.add(Uint8List.fromList(message));
    }
    // Text frames are control messages; none is sent by the server yet.
  }

  void _finish() {
    if (_closed.isCompleted) return;
    final code = _channel.closeCode;
    final reason = _closing
        ? TerminalCloseReason.closedByClient
        : code == normalClosure
        ? TerminalCloseReason.sessionEnded
        : TerminalCloseReason.connectionLost;
    _closed.complete(
      TerminalClosure(
        reason: reason,
        code: code,
        message: _channel.closeReason,
      ),
    );
    unawaited(_subscription.cancel());
    unawaited(_output.close());
  }
}
