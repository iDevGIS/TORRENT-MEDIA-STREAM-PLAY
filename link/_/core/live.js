// A seat in the PC's live room (the PC's side: app/p2pstream/deck/live.py; the phone's twin: mobile/lib/deck/live_rtc.dart).
// The PC makes the offer (picture H.264 + sound Opus); the browser answers with its candidates in the SDP (no
// trickle) and only receives: no camera, no microphone, no permissions. The SDP and the TURN login are never logged.
const GATHER = 6000;          // gathering waits at most this long,
const LAST_CANDIDATE = 250;   // and only this much more once the TURN candidate is in

/** The answer with its candidates, as soon as the useful ones are in. */
export async function answerOf(pc) {
  const gathered = new Promise((resolve) => {
    let relayed = false;
    pc.onicegatheringstatechange = () => { if (pc.iceGatheringState === 'complete') resolve(); };
    pc.onicecandidate = (e) => {
      if (!e.candidate) return resolve();
      if (!relayed && e.candidate.candidate.includes(' typ relay')) { relayed = true; setTimeout(resolve, LAST_CANDIDATE); }
    };
    setTimeout(resolve, GATHER);
  });
  await pc.setLocalDescription(await pc.createAnswer());
  await gathered;
  const sdp = pc.localDescription ? pc.localDescription.sdp : '';
  if (!sdp.startsWith('v=0')) throw new Error('no usable sdp');
  return sdp;
}

export class LiveSeat {
  /** `tell()` is called whenever phase / err / quiet change. */
  constructor(deck, video, tell) {
    this.deck = deck; this.video = video; this.tell = tell || (() => {});
    this.phase = 'idle';      // idle | joining | live | error
    this.err = '';            // full | ended | not_found | failed | lost
    this.quiet = false;       // the browser would not start the sound without a tap
    this.muted = false;
    this.pc = null;
    this._gen = 0;
  }

  _set(phase, err = '') { this.phase = phase; this.err = err; this.tell(); }

  async join(profile) {
    const gen = ++this._gen;
    this._close();
    this._set('joining');
    const deck = this.deck;
    const ice = await deck.cmd('p2p.ice', {}, 10000);
    if (gen !== this._gen) return;
    const a = await deck.cmd('live.join', { profile }, 30000);
    if (gen !== this._gen) return;
    if (!a.ok || typeof a.r.sdp !== 'string') return this._set('error', a.err || 'failed');
    let pc;
    try {
      pc = this.pc = new RTCPeerConnection({ iceServers: ice.ok && Array.isArray(ice.r.ice) ? ice.r.ice : [], bundlePolicy: 'max-bundle' });
      const stream = new MediaStream();
      pc.ontrack = (e) => {
        stream.addTrack(e.track);
        if (e.track.kind === 'audio') e.track.enabled = !this.muted;
        if (this.video.srcObject !== stream) this.video.srcObject = stream;
        this._play();
      };
      pc.onconnectionstatechange = () => {
        if (this.pc !== pc) return;
        if (pc.connectionState === 'connected') this._set('live');
        else if (pc.connectionState === 'failed' || pc.connectionState === 'closed') { this._close(); this._set('error', 'lost'); }
      };
      await pc.setRemoteDescription({ type: 'offer', sdp: a.r.sdp });
      const sdp = await answerOf(pc);
      if (gen !== this._gen) return;
      const b = await deck.cmd('live.answer', { sdp }, 20000);
      if (gen !== this._gen) return;
      if (!b.ok) throw new Error(b.err || 'failed');
    } catch (e) {
      if (gen !== this._gen) return;
      this._close();
      deck.cmd('live.leave');
      this._set('error', 'failed');
    }
  }

  /** Starts the picture; a browser that refuses sound without a tap plays silent until `unquiet()`. */
  _play() {
    const v = this.video;
    const p = v.play();
    if (p && p.catch) p.catch(() => { if (!v.muted) { v.muted = true; this.quiet = true; this.tell(); const q = v.play(); if (q && q.catch) q.catch(() => {}); } });
  }

  unquiet() { this.video.muted = false; this.quiet = false; this._play(); this.tell(); }

  /** Only here: the room goes on for everyone else. */
  mute(on) {
    this.muted = on;
    if (this.pc) for (const r of this.pc.getReceivers()) if (r.track && r.track.kind === 'audio') r.track.enabled = !on;
    this.tell();
  }

  _close() {
    const pc = this.pc;
    this.pc = null;
    if (pc) { pc.ontrack = null; pc.onconnectionstatechange = null; try { pc.close(); } catch (e) { /* closed */ } }
    this.video.srcObject = null;
    this.video.muted = false;
    this.quiet = false;
  }

  /** Gives the seat back (`tellPc` false: the room is gone already). */
  leave(tellPc = true) {
    this._gen++;
    const had = this.phase !== 'idle';
    this._close();
    if (had && tellPc) this.deck.cmd('live.leave');
    this.phase = 'idle'; this.err = '';
  }
}
