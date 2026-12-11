// The live room's picture and sound (TMSP Deck Live; the PC's side is app/p2pstream/deck/live.py).
// The PC makes the offer (live.join): one H.264 video and one Opus audio track, the same packets it sends every phone
// in the room. The phone answers with its candidates in the SDP (no trickle) through live.answer. At home the
// candidates are the LAN's; away from home the phone asks the relay's TURN first (p2p.ice), as the P2P line does.
// SDP and the TURN credential are never logged.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../core/session.dart';
import 'deck.dart';
import 'p2p.dart' show kP2pGather, kP2pLastCandidate;

class LiveRtc {
  LiveRtc._(this._pc, this.renderer) {
    _pc.onIceGatheringState = (s) {
      if (s == RTCIceGatheringState.RTCIceGatheringStateComplete && !_gathered.isCompleted) _gathered.complete();
    };
    _pc.onIceCandidate = (c) {
      if (_relayed || !(c.candidate ?? '').contains(' typ relay')) return;
      _relayed = true;
      Timer(kP2pLastCandidate, () {
        if (!_gathered.isCompleted) _gathered.complete();
      });
    };
    _pc.onTrack = (e) {
      if (e.track.kind == 'audio') {
        _sound = e.track;
        e.track.enabled = !_muted;
      }
      if (e.track.kind == 'video' && e.streams.isNotEmpty) {
        renderer.srcObject = e.streams.first;
        showing.value = true;
      }
    };
    _pc.onConnectionState = (s) {
      state.value = s;
      if (s == RTCPeerConnectionState.RTCPeerConnectionStateFailed || s == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
        unawaited(close());
      }
    };
  }

  final RTCPeerConnection _pc;
  final RTCVideoRenderer renderer;
  final _gathered = Completer<void>();
  bool _relayed = false;
  MediaStreamTrack? _sound;
  bool _muted = false;

  /// The room's sound off on this phone only (the picture goes on; the others still hear it).
  set muted(bool v) {
    _muted = v;
    _sound?.enabled = !v;
  }
  bool _closed = false;
  final _done = Completer<void>();

  /// The picture has arrived (until then the screen shows the room's poster).
  final showing = ValueNotifier<bool>(false);
  final state = ValueNotifier<RTCPeerConnectionState?>(null);

  /// Completes when the room's connection is gone (left, ended by the PC, or lost).
  Future<void> get done => _done.future;

  /// Joins the room on [deck]'s PC. Throws [TmspError] with the PC's reason: full, ended, not_found, failed.
  static Future<LiveRtc> join(Deck deck) async {
    var ice = const <Map<String, dynamic>>[];
    if (deck.via != 'lan') {
      final r = await deck.cmd('p2p.ice');
      if (r.ok && r.r['ice'] is List) ice = [for (final x in r.r['ice'] as List) if (x is Map) Map<String, dynamic>.from(x)];
    }
    final r = await deck.cmd('live.join', {'profile': deck.liveProfile});
    if (!r.ok) throw TmspError(r.err ?? 'failed');
    final offer = r.r['sdp'];
    if (offer is! String || !offer.startsWith('v=0')) throw const TmspError('failed');
    final renderer = RTCVideoRenderer();
    await renderer.initialize();
    final pc = await createPeerConnection({'iceServers': ice, 'sdpSemantics': 'unified-plan', 'bundlePolicy': 'max-bundle'});
    final rtc = LiveRtc._(pc, renderer).._muted = deck.liveMuted;
    try {
      await pc.setRemoteDescription(RTCSessionDescription(offer, 'offer'));
      await pc.setLocalDescription(await pc.createAnswer({}));
      await rtc._gathered.future.timeout(kP2pGather, onTimeout: () {});
      final sdp = (await pc.getLocalDescription())?.sdp ?? '';
      if (!sdp.startsWith('v=0')) throw const TmspError('failed');
      final a = await deck.cmd('live.answer', {'sdp': sdp});
      if (!a.ok) throw TmspError(a.err ?? 'failed');
      // the picture goes after the seat is taken (one frame of its own, ~8 KB)
      if (deck.livePic.isNotEmpty) unawaited(deck.cmd('live.profile', deck.liveProfileFull));
      if (!kIsWeb) {
        try {
          await Helper.setSpeakerphoneOn(true); // a film, not a call: the loudspeaker, not the earpiece
        } on Object {
          // a desktop build has no speakerphone
        }
      }
      return rtc;
    } on Object {
      await rtc.close();
      rethrow;
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      renderer.srcObject = null;
      await renderer.dispose();
    } on Object {
      // gone already
    }
    // dispose, not just close (flutter_webrtc 1.7.0 on iOS; see p2p.dart)
    try {
      await _pc.dispose();
    } on Object {
      // gone already
    }
    if (!_done.isCompleted) _done.complete();
  }
}
