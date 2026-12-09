// Playing on in the background (screen off, another app): audio_service runs Android's media playback service with
// its notification (and iOS's background audio, UIBackgroundModes), so the system leaves the player alone. The
// notification, the lock screen and a headset's buttons come back here and go to the player on screen.
import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

class Playback extends BaseAudioHandler with SeekHandler {
  static Playback? _it;

  /// The one handler, or null when the service could not start (the player then plays only in the foreground).
  static Playback? get it => _it;

  static Future<void> init() async {
    try {
      _it = await AudioService.init(
        builder: Playback.new,
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.idevgis.tmspdeck.playback',
          androidNotificationChannelName: 'Playing',
          androidNotificationChannelDescription: 'What plays from your PC, with its controls',
          androidNotificationOngoing: true,
          androidStopForegroundOnPause: true,
        ),
      );
    } on Object catch (e) {
      debugPrint('playback service: $e');
    }
  }

  Player? _player;
  VoidCallback? _next, _previous;
  final _subs = <StreamSubscription<Object?>>[];

  /// The player on screen takes the controls (one at a time: the last one opened).
  void attach(Player p, {VoidCallback? next, VoidCallback? previous}) {
    _drop();
    _player = p;
    _next = next;
    _previous = previous;
    _subs.addAll([
      p.stream.playing.listen((_) => _emit()),
      p.stream.buffering.listen((_) => _emit()),
      p.stream.completed.listen((_) => _emit()),
      // the system moves the position on by itself while playing: tell it only about jumps
      p.stream.position.listen((pos) {
        final s = playbackState.value;
        final expected = s.playing ? s.updatePosition + DateTime.now().difference(s.updateTime) * s.speed : s.updatePosition;
        if ((pos - expected).abs() > const Duration(seconds: 2)) _emit();
      }),
    ]);
    _emit();
  }

  /// What plays now: title, artist (or the video's name), cover, length.
  void show({required String id, required String title, String artist = '', String album = '', String cover = '', Duration? length}) {
    mediaItem.add(MediaItem(
        id: id, title: title, artist: artist.isEmpty ? null : artist, album: album.isEmpty ? null : album,
        artUri: cover.isEmpty ? null : Uri.tryParse(cover), duration: length != null && length > Duration.zero ? length : null));
  }

  /// The player is gone: the notification goes and the service may stop.
  void detach(Player p) {
    if (_player != p) return;
    _drop();
    playbackState.add(PlaybackState(processingState: AudioProcessingState.idle, playing: false));
  }

  void _drop() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    _player = null;
    _next = _previous = null;
  }

  void _emit() {
    final p = _player;
    if (p == null) return;
    final s = p.state;
    final controls = [
      if (_previous != null) MediaControl.skipToPrevious,
      s.playing ? MediaControl.pause : MediaControl.play,
      if (_next != null) MediaControl.skipToNext,
    ];
    playbackState.add(playbackState.value.copyWith(
      controls: controls,
      systemActions: const {MediaAction.seek, MediaAction.seekForward, MediaAction.seekBackward},
      androidCompactActionIndices: [for (var i = 0; i < controls.length; i++) i],
      processingState: s.completed
          ? AudioProcessingState.completed
          : s.buffering
              ? AudioProcessingState.buffering
              : AudioProcessingState.ready,
      playing: s.playing,
      updatePosition: s.position,
      bufferedPosition: s.buffer,
      speed: s.rate,
    ));
  }

  @override
  Future<void> play() async => _player?.play();

  @override
  Future<void> pause() async => _player?.pause();

  @override
  Future<void> stop() async => _player?.pause();

  @override
  Future<void> seek(Duration position) async => _player?.seek(position);

  @override
  Future<void> fastForward() async => _jump(const Duration(seconds: 10));

  @override
  Future<void> rewind() async => _jump(const Duration(seconds: -10));

  Future<void> _jump(Duration by) async {
    final p = _player;
    if (p != null) await p.seek(p.state.position + by);
  }

  @override
  Future<void> skipToNext() async => _next?.call();

  @override
  Future<void> skipToPrevious() async => _previous?.call();
}
