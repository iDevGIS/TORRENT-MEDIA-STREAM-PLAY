// Watching a video from the PC. `play` answers with a URL on the PC's LAN address (a random one-time path); the PC
// rushes the pieces the player asks for, so the video plays while it downloads. libmpv (media_kit) plays MKV, HEVC
// and the rest on both Android and iOS. The phone's own watch position goes back to the PC every 10 s.
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../deck/deck.dart';

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key, required this.deck, required this.id, required this.title, this.episode = -1});
  final Deck deck;
  final String id;
  final String title;
  final int episode;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  late final player = Player();
  late final controller = VideoController(player);
  String phase = 'asking'; // asking | waiting | playing | error
  String error = '';
  int episode = -1;
  Timer? _save;
  int _tries = 0;

  @override
  void initState() {
    super.initState();
    episode = widget.episode;
    _start();
  }

  Future<void> _start() async {
    setState(() => phase = 'asking');
    final r = await widget.deck.cmd('play', {'id': widget.id, if (episode >= 0) 'episode': episode});
    if (!mounted) return;
    if (!r.ok) {
      if (r.err == 'not_ready' && _tries++ < 6) {
        // the PC is still getting the start and the end of the file from peers
        setState(() => phase = 'waiting');
        Timer(const Duration(seconds: 2), () {
          if (mounted) _start();
        });
        return;
      }
      setState(() {
        phase = 'error';
        error = errorText(r.err ?? '');
      });
      return;
    }
    episode = (r.r['episode'] as int?) ?? episode;
    final resume = (r.r['resume'] as num?)?.toDouble() ?? 0;
    await player.open(Media(r.r['url'] as String), play: true);
    if (resume > 5) {
      // seek once the file is open
      late StreamSubscription<Duration> sub;
      sub = player.stream.duration.listen((d) {
        if (d > Duration.zero) {
          player.seek(Duration(milliseconds: (resume * 1000).round()));
          sub.cancel();
        }
      });
    }
    setState(() => phase = 'playing');
    _save = Timer.periodic(const Duration(seconds: 10), (_) => _report());
  }

  Future<void> _report() async {
    final pos = player.state.position.inMilliseconds / 1000;
    final dur = player.state.duration.inMilliseconds / 1000;
    if (dur <= 0) return;
    await widget.deck.cmd('position', {'id': widget.id, if (episode >= 0) 'episode': episode, 'position': pos, 'duration': dur});
  }

  @override
  void dispose() {
    _save?.cancel();
    final pos = player.state.position.inMilliseconds / 1000;
    final dur = player.state.duration.inMilliseconds / 1000;
    if (dur > 0) {
      widget.deck.cmd('position', {'id': widget.id, if (episode >= 0) 'episode': episode, 'position': pos, 'duration': dur});
    }
    widget.deck.cmd('stop', {'id': widget.id}); // the PC closes the stream (and pauses the video again if it was)
    player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Stack(children: [
            if (phase == 'playing') Positioned.fill(child: Video(controller: controller)),
            if (phase != 'playing')
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    if (phase != 'error') const CircularProgressIndicator(color: Colors.white),
                    const SizedBox(height: 18),
                    Text(
                      phase == 'error' ? error : phase == 'waiting' ? 'Getting the video from peers…' : 'Asking the PC…',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white70, fontSize: 15, height: 1.4),
                    ),
                    if (phase == 'error') ...[
                      const SizedBox(height: 14),
                      OutlinedButton(onPressed: () {
                        _tries = 0;
                        _start();
                      }, child: const Text('Try again')),
                    ],
                  ]),
                ),
              ),
            Positioned(
              left: 4,
              top: 4,
              child: IconButton(
                icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ]),
        ),
      );
}
