// Straight to the PC from outside the home (TMSP Deck 2b; the PC's side is app/p2pstream/deck/p2p.py).
// Desktop Deck's desk_rtc (D-125) with a second channel: one RTCPeerConnection, set up through the sealed relay
// session (p2p.ice, then p2p.offer), the phone making the offer and two ordered, reliable data channels:
//   "deck"  the same sealed tmsp/1 frames as the LAN and the relay (a FrameLink; the phone signs in again)
//   "http"  a tunnel to the PC's own servers: the PC names them http://pc.p2p:<port>/..., and [P2pTunnel] serves
//           them on this phone's loopback, so the player, the HLS proxy and covers work as at home.
// No tracks, no getUserMedia: no new permissions. Candidates go into the SDP (no trickle). SDP and the TURN
// credential are never logged.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../core/link.dart';

/// Gathering waits at most this long; and only [kP2pLastCandidate] more once the TURN candidate is in.
const Duration kP2pGather = Duration(seconds: 6);
const Duration kP2pLastCandidate = Duration(milliseconds: 250);

/// From the offer to both channels open (the PC's SETUP).
const Duration kP2pSetup = Duration(seconds: 25);

/// After the relay connects, the phone tries P2P this soon, and again this often while it stays on the relay.
const Duration kP2pFirst = Duration(seconds: 1);
const Duration kP2pAgain = Duration(seconds: 45);

/// What the PC's frames call its servers over P2P (its deck/p2p.py P2P_ORIGIN).
const String kP2pOrigin = 'http://pc.p2p:';

class RtcPeer {
  RtcPeer._(this._pc) {
    _pc.onIceGatheringState = (s) {
      if (s == RTCIceGatheringState.RTCIceGatheringStateComplete && !_gathered.isCompleted) _gathered.complete();
    };
    // "Complete" can take seconds after the useful candidates are in; the TURN candidate comes last of those.
    _pc.onIceCandidate = (c) {
      if (_relayed || !(c.candidate ?? '').contains(' typ relay')) return;
      _relayed = true;
      Timer(kP2pLastCandidate, () {
        if (!_gathered.isCompleted) _gathered.complete();
      });
    };
    _pc.onConnectionState = (s) {
      if (s == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
          s == RTCPeerConnectionState.RTCPeerConnectionStateClosed ||
          s == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
        unawaited(close());
      }
    };
    _link.future.then((_) {}, onError: (Object _) {});
    _tunnelOpen.future.then((_) {}, onError: (Object _) {});
  }

  static Future<RtcPeer> create(List<Map<String, dynamic>> ice) async =>
      RtcPeer._(await createPeerConnection({'iceServers': ice, 'sdpSemantics': 'unified-plan', 'bundlePolicy': 'max-bundle'}));

  final RTCPeerConnection _pc;
  final _gathered = Completer<void>();
  bool _relayed = false;
  final _link = Completer<FrameLink>();
  final _tunnelOpen = Completer<void>();
  RTCDataChannel? _deck, _http;
  _ChannelLink? _open;
  P2pTunnel? tunnel;
  bool _closed = false;
  final _done = Completer<void>();

  /// Completes when the connection is gone (closed here, or by the network).
  Future<void> get done => _done.future;

  /// The "deck" channel, open.
  Future<FrameLink> get link => _link.future;

  /// Makes both channels and the offer, with its candidates.
  Future<String> offer() async {
    _deck = await _pc.createDataChannel('deck', RTCDataChannelInit()..ordered = true);
    _http = await _pc.createDataChannel('http', RTCDataChannelInit()..ordered = true);
    _watch(_deck!, () {
      if (_closed || _link.isCompleted) return;
      _open = _ChannelLink(_deck!, close);
      _link.complete(_open!);
    });
    _watch(_http!, () async {
      if (_closed || _tunnelOpen.isCompleted) return;
      tunnel = await P2pTunnel.start(_http!);
      _tunnelOpen.complete();
    });
    _deck!.onMessage = (m) {
      if (!m.isBinary) _open?._got(m.text);
    };
    _http!.onMessage = (m) => tunnel?.got(m);
    await _pc.setLocalDescription(await _pc.createOffer({}));
    await _gathered.future.timeout(kP2pGather, onTimeout: () {});
    final sdp = (await _pc.getLocalDescription())?.sdp ?? '';
    if (!sdp.startsWith('v=0')) throw StateError('no usable sdp');
    return sdp;
  }

  void _watch(RTCDataChannel ch, void Function() opened) {
    ch.onDataChannelState = (s) {
      if (s == RTCDataChannelState.RTCDataChannelOpen) {
        opened();
      } else if (s == RTCDataChannelState.RTCDataChannelClosed || s == RTCDataChannelState.RTCDataChannelClosing) {
        unawaited(close());
      }
    };
  }

  /// The PC's answer; then both channels open (or it gives up after [kP2pSetup]).
  Future<FrameLink> accept(String answer) async {
    await _pc.setRemoteDescription(RTCSessionDescription(answer, 'answer'));
    final l = await _link.future.timeout(kP2pSetup);
    await _tunnelOpen.future.timeout(kP2pSetup);
    return l;
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    if (!_link.isCompleted) _link.completeError(StateError('p2p closed'));
    if (!_tunnelOpen.isCompleted) _tunnelOpen.completeError(StateError('p2p closed'));
    _open?._end();
    await tunnel?.close();
    _pc.onIceGatheringState = null;
    _pc.onIceCandidate = null;
    _pc.onConnectionState = null;
    for (final ch in [_deck, _http]) {
      if (ch == null) continue;
      ch.onMessage = null;
      ch.onDataChannelState = null;
      try {
        await ch.close();
      } on Object {
        // gone already
      }
    }
    // dispose, not just close: flutter_webrtc 1.7.0 crashes on iOS when the app is swiped away with a connection
    // still in its map (WebRtcTeardown in the iOS AppDelegate)
    try {
      await _pc.dispose();
    } on Object {
      // gone already
    }
    if (!_done.isCompleted) _done.complete();
  }
}

/// The open "deck" channel as a FrameLink. Closing it ends the whole connection.
class _ChannelLink implements FrameLink {
  _ChannelLink(this._ch, this._closePeer);
  final RTCDataChannel _ch;
  final Future<void> Function() _closePeer;
  final _in = StreamController<String>();
  bool _closed = false;

  void _got(String text) {
    if (!_closed) _in.add(text);
  }

  void _end() {
    if (_closed) return;
    _closed = true;
    unawaited(_in.close());
  }

  @override
  Stream<String> get incoming => _in.stream;

  @override
  void send(String text) {
    if (_closed) return;
    _ch.send(RTCDataChannelMessage(text)).catchError((Object _) {});
  }

  @override
  Future<void> close() async {
    _end();
    await _closePeer();
  }
}

/// The "http" channel served on this phone's loopback: `http://127.0.0.1:<port>/<PC port>/<path>` goes to the PC as
/// `{"i","p","u","r"?}` and comes back as a head, binary chunks (`<i: 4 bytes BE><bytes>`) and an end.
class P2pTunnel {
  P2pTunnel._(this._ch, this._server) {
    _server.listen(_serve, onError: (_) {});
  }

  static Future<P2pTunnel> start(RTCDataChannel ch) async =>
      P2pTunnel._(ch, await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final RTCDataChannel _ch;
  final HttpServer _server;
  final _open = <int, _Req>{};
  int _next = 1;
  bool _closed = false;

  /// A URL the PC gave (`http://pc.p2p:<port>/...`) as this phone reaches it; other URLs stay as they are.
  String local(String url) =>
      url.startsWith(kP2pOrigin) ? 'http://127.0.0.1:${_server.port}/${url.substring(kP2pOrigin.length)}' : url;

  void got(RTCDataChannelMessage m) {
    if (m.isBinary) {
      final b = m.binary;
      if (b.length < 4) return;
      final i = ByteData.sublistView(b, 0, 4).getUint32(0);
      _open[i]?.body.add(Uint8List.sublistView(b, 4));
      return;
    }
    final Object? r;
    try {
      r = jsonDecode(m.text);
    } on FormatException {
      return;
    }
    if (r is! Map || r['i'] is! int) return;
    final req = _open[r['i'] as int];
    if (req == null) return;
    if (r['s'] is int && !req.head.isCompleted) {
      req.head.complete((r['s'] as int, (r['h'] as Map?)?.cast<String, dynamic>() ?? const {}));
    }
    if (r['e'] == 1) req.end();
  }

  Future<void> _serve(HttpRequest r) async {
    final res = r.response;
    final segs = r.uri.pathSegments;
    final port = segs.isEmpty ? null : int.tryParse(segs.first);
    if (_closed || port == null || r.method != 'GET') {
      res.statusCode = HttpStatus.notFound;
      await res.close().catchError((Object _) {});
      return;
    }
    final i = _next++;
    final req = _open[i] = _Req();
    final rest = r.uri.path.substring(segs.first.length + 1);
    final path = (rest.isEmpty ? '/' : rest) + (r.uri.hasQuery ? '?${r.uri.query}' : '');
    _send({'i': i, 'p': port, 'u': path, if (r.headers.value('range') != null) 'r': r.headers.value('range')});
    try {
      final (status, head) = await req.head.future.timeout(const Duration(seconds: 60));
      res.statusCode = status;
      res.headers.clear();
      for (final MapEntry(:key, :value) in head.entries) {
        if (key == 'content-length') {
          res.contentLength = int.tryParse('$value') ?? -1;
        } else {
          res.headers.set(key, '$value');
        }
      }
      await res.addStream(req.body.stream);
      await res.close();
    } on Object {
      // the player left (a seek) or the channel went: stop the PC sending the rest
      if (_open.containsKey(i)) _send({'i': i, 'x': 1});
      try {
        if (!req.head.isCompleted) res.statusCode = HttpStatus.badGateway;
        await res.close();
      } on Object {
        // gone
      }
    } finally {
      _open.remove(i)?.end();
    }
  }

  void _send(Map<String, dynamic> m) {
    if (!_closed) _ch.send(RTCDataChannelMessage(jsonEncode(m))).catchError((Object _) {});
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    for (final r in _open.values) {
      if (!r.head.isCompleted) r.head.completeError(StateError('p2p closed'));
      r.end();
    }
    _open.clear();
    await _server.close(force: true);
  }
}

class _Req {
  final head = Completer<(int, Map<String, dynamic>)>();
  final body = StreamController<List<int>>();

  void end() {
    if (!body.isClosed) unawaited(body.close());
  }
}
