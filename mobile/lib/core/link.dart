// A connection that carries text frames (one JSON object each). LAN = a WebSocket to the PC; tests use [MemoryLink].
// Adapted from Desktop Deck's frame_link.dart / ws_link.dart.
import 'dart:async';
import 'dart:io';

import 'tmsp_crypto.dart' show kMaxFrameBytes;

abstract interface class FrameLink {
  Stream<String> get incoming;
  void send(String text);
  Future<void> close();
}

class MemoryLink implements FrameLink {
  MemoryLink._(this._in, this._out);

  static (MemoryLink, MemoryLink) pair() {
    final ab = StreamController<String>();
    final ba = StreamController<String>();
    return (MemoryLink._(ba, ab), MemoryLink._(ab, ba));
  }

  final StreamController<String> _in;
  final StreamController<String> _out;
  bool _closed = false;

  @override
  Stream<String> get incoming => _in.stream;

  @override
  void send(String text) {
    if (!_closed) _out.add(text);
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    unawaited(_out.close());
  }
}

class WebSocketLink implements FrameLink {
  WebSocketLink(this._ws) {
    _ws.pingInterval = const Duration(seconds: 20);
    _ws.listen(
      (data) {
        if (data is! String || data.length > kMaxFrameBytes) {
          close();
          return;
        }
        if (!_in.isClosed) _in.add(data);
      },
      onDone: _end,
      onError: (_) => _end(),
      cancelOnError: true,
    );
  }

  /// The timeout really gives up: the connect is aborted and a socket that opens late is closed.
  static Future<WebSocketLink> connect(Uri uri, {Duration timeout = const Duration(seconds: 5)}) async {
    final client = HttpClient()..connectionTimeout = timeout;
    final pending = WebSocket.connect(uri.toString(), customClient: client);
    try {
      final ws = await pending.timeout(timeout);
      client.close();
      return WebSocketLink(ws);
    } on Object {
      client.close(force: true);
      pending.then((ws) => ws.close(), onError: (_) {}).ignore();
      rethrow;
    }
  }

  /// Every address of the PC at once; the first that answers wins.
  static Future<WebSocketLink> connectFirst(List<Uri> uris, {Duration timeout = const Duration(seconds: 5)}) {
    final c = Completer<WebSocketLink>();
    if (uris.isEmpty) return Future.error(const SocketException('no address'));
    var left = uris.length;
    for (final u in uris) {
      connect(u, timeout: timeout).then(
        (l) => c.isCompleted ? l.close() : c.complete(l),
        onError: (Object e) {
          if (--left == 0 && !c.isCompleted) c.completeError(e);
        },
      );
    }
    return c.future;
  }

  final WebSocket _ws;
  final _in = StreamController<String>();
  bool _closed = false;

  @override
  Stream<String> get incoming => _in.stream;

  @override
  void send(String text) {
    if (!_closed) _ws.add(text);
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    unawaited(_ws.close(WebSocketStatus.normalClosure).catchError((_) {}));
    _end();
  }

  void _end() {
    _closed = true;
    if (!_in.isClosed) unawaited(_in.close());
  }
}
