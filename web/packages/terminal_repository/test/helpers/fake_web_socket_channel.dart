import 'dart:async';

import 'package:stream_channel/stream_channel.dart';
import 'package:termote_api_client/termote_api_client.dart';

/// An in-memory [WebSocketChannel]: the test plays the server.
class FakeWebSocketChannel extends StreamChannelMixin<dynamic>
    implements WebSocketChannel {
  final _incoming = StreamController<dynamic>();

  /// Frames sent by the client, in order.
  final sent = <Object?>[];

  /// Whether the client closed the sink.
  bool sinkClosed = false;

  /// The close code the client closed the sink with.
  int? sinkCloseCode;

  @override
  int? closeCode;

  @override
  String? closeReason;

  @override
  String? get protocol => null;

  @override
  Future<void> get ready => Future.value();

  @override
  Stream<dynamic> get stream => _incoming.stream;

  @override
  late final WebSocketSink sink = _FakeWebSocketSink(this);

  /// Whether the client is listening to [stream].
  bool get hasListener => _incoming.hasListener;

  /// Whether the client paused [stream].
  bool get isPaused => _incoming.isPaused;

  /// The server sends [frame].
  void serverSend(Object frame) => _incoming.add(frame);

  /// The connection fails with [error].
  void serverError(Object error) => _incoming.addError(error);

  /// The server closes the socket.
  Future<void> serverClose([int? code, String? reason]) {
    closeCode = code;
    closeReason = reason;
    return _incoming.close();
  }
}

class _FakeWebSocketSink implements WebSocketSink {
  new(this._channel);

  final FakeWebSocketChannel _channel;
  final _done = Completer<void>();

  @override
  void add(Object? data) {
    if (_channel.sinkClosed) throw StateError('Sink closed');
    _channel.sent.add(data);
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      throw UnimplementedError();

  @override
  Future<void> addStream(Stream<Object?> stream) => throw UnimplementedError();

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {
    _channel
      ..sinkClosed = true
      ..sinkCloseCode = closeCode;
    // The server echoes the close frame.
    await _channel.serverClose(closeCode, closeReason);
    _done.complete();
  }

  @override
  Future<void> get done => _done.future;
}
