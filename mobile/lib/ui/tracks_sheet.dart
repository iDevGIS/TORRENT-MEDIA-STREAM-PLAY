// Sound & subtitles (design 04d): the video's sound tracks and its subtitles, opened from the CC button on the
// picture. With the original file the phone's own player switches them; with Auto or a size the PC makes the picture
// again with the sound picked and the subtitle burned in (deck/hls.py), from where the video is. The torrent's
// subtitle files (.srt, .ass) always load on the phone, over the picture.
import 'package:material_ui/material_ui.dart';

import 'kit.dart';

class TrackPick {
  const TrackPick(this.key, this.name, this.sub, {this.lang = ''});

  /// `a<id>` a sound track, `t<id>` a subtitle in the file, `f<k>` a subtitle file, `off` no subtitles.
  final String key;
  final String name, sub;

  /// Its language as the file names it ("tha", "en"): remembered for the next video.
  final String lang;
}

const _names = {
  'tha': 'Thai', 'th': 'Thai', 'eng': 'English', 'en': 'English', 'jpn': 'Japanese', 'ja': 'Japanese', 'jp': 'Japanese',
  'kor': 'Korean', 'ko': 'Korean', 'chi': 'Chinese', 'zho': 'Chinese', 'zh': 'Chinese', 'chs': 'Chinese (Simplified)',
  'cht': 'Chinese (Traditional)', 'vie': 'Vietnamese', 'vi': 'Vietnamese', 'ind': 'Indonesian', 'id': 'Indonesian',
  'may': 'Malay', 'msa': 'Malay', 'ms': 'Malay', 'fre': 'French', 'fra': 'French', 'fr': 'French', 'ger': 'German',
  'deu': 'German', 'de': 'German', 'spa': 'Spanish', 'es': 'Spanish', 'por': 'Portuguese', 'pt': 'Portuguese',
  'ita': 'Italian', 'it': 'Italian', 'rus': 'Russian', 'ru': 'Russian', 'hin': 'Hindi', 'hi': 'Hindi', 'ara': 'Arabic',
  'ar': 'Arabic', 'tur': 'Turkish', 'tr': 'Turkish', 'dut': 'Dutch', 'nld': 'Dutch', 'nl': 'Dutch', 'pol': 'Polish',
  'pl': 'Polish', 'swe': 'Swedish', 'sv': 'Swedish', 'lao': 'Lao', 'khm': 'Khmer', 'bur': 'Burmese', 'mya': 'Burmese',
  'fil': 'Filipino', 'tgl': 'Filipino', 'und': '',
};

/// "Thai", or the code itself when it isn't a known one; '' for none.
String langName(String code) => _names[code.toLowerCase()] ?? code.toUpperCase();

/// The language a subtitle file's name ends in: "Movie.th.srt" → "th", "Movie.eng.forced.ass" → "eng".
String fileLang(String name) {
  final m = RegExp(r'[._ -]([a-zA-Z]{2,3})(?:[._-](?:forced|sdh|cc))?\.[a-zA-Z0-9]+$').firstMatch(name);
  final code = m?.group(1)?.toLowerCase() ?? '';
  return _names.containsKey(code) ? code : '';
}

/// "5.1", "Stereo"…
String channelsText(int n) => n == 1 ? 'Mono' : n == 2 ? 'Stereo' : n == 6 ? '5.1' : n == 8 ? '7.1' : n > 0 ? '$n ch' : '';

/// A sound or subtitle track's row: its title, else its language, else "Track n"; under it the language (when the
/// title is something else), the codec and the channels.
TrackPick trackPick(String key, {required int no, String title = '', String lang = '', String codec = '', int channels = 0, bool forced = false}) {
  final ln = langName(lang);
  final name = title.isNotEmpty ? title : ln.isNotEmpty ? ln : 'Track $no';
  final sub = [
    if (title.isNotEmpty && ln.isNotEmpty) ln,
    if (codec.isNotEmpty) codec.toUpperCase(),
    channelsText(channels),
    if (forced) 'forced',
  ].where((s) => s.isNotEmpty).join(' · ');
  return TrackPick(key, name, sub, lang: lang);
}

/// Shows the sheet; the key picked comes back (null: closed; 'style': the Subtitle style row). [burned]: Auto/sizes, where a subtitle in the file is
/// drawn into the picture by the PC (said under the heading).
Future<String?> showTracksSheet(BuildContext context,
        {required List<TrackPick> audio, required List<TrackPick> subs, required String audioOn, required String subOn, bool burned = false}) =>
    showDeckSheet<String>(context, (ctx) {
      final t = Tok.of(ctx);
      Widget row(TrackPick p, bool on) => Padding(
            padding: const EdgeInsets.only(top: 8),
            child: _Row(pick: p, on: on, onTap: () => Navigator.of(ctx).pop(p.key)),
          );
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Sound & subtitles', style: sora(22, color: t.text)),
        const SizedBox(height: 14),
        Row(children: [
          Ico('audio', size: 16, color: t.dim),
          const SizedBox(width: 6),
          Text('Sound', style: tx(13, w: 800, color: t.dim)),
        ]),
        if (audio.isEmpty)
          Padding(padding: const EdgeInsets.only(top: 8), child: Text('This video has one sound track.', style: tx(12.5, color: t.dim)))
        else
          for (final p in audio) row(p, p.key == audioOn),
        const SizedBox(height: 18),
        Row(children: [
          Ico('cc', size: 16, color: t.dim),
          const SizedBox(width: 6),
          Text('Subtitles', style: tx(13, w: 800, color: t.dim)),
        ]),
        for (final p in subs) row(p, p.key == subOn),
        const SizedBox(height: 10),
        Tap(
          onTap: () => Navigator.of(ctx).pop('style'),
          label: 'Subtitle style',
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: t.line)),
            child: Row(children: [
              Ico('tune', size: 17, color: t.accentInk),
              const SizedBox(width: 10),
              Expanded(child: Text('Subtitle style', style: tx(14.5, w: 700, color: t.text))),
              Text('Font, colour, size', style: tx(11.5, color: t.dim)),
              const SizedBox(width: 6),
              Ico('chevR', size: 15, color: t.dim),
            ]),
          ),
        ),
        const SizedBox(height: 12),
        Text(
            burned
                ? 'Your PC makes this picture for the phone: a sound track or a subtitle from the video starts again from here, in a moment.'
                : 'Subtitle files that came with the video show over the picture.',
            style: tx(11.5, color: t.dim, height: 1.45)),
      ]);
    });

class _Row extends StatelessWidget {
  const _Row({required this.pick, required this.on, required this.onTap});
  final TrackPick pick;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final ink = on ? kInk : t.text;
    return Tap(
      onTap: onTap,
      label: pick.name,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          gradient: on ? kGrad : null,
          color: on ? null : t.tile,
          borderRadius: BorderRadius.circular(18),
          border: on ? null : Border.all(color: t.line),
        ),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(pick.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(14.5, w: 700, color: ink)),
              if (pick.sub.isNotEmpty)
                Text(pick.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(11.5, color: ink.withValues(alpha: .78))),
            ]),
          ),
          if (on) Ico('check', size: 18, color: ink, stroke: 2.4),
        ]),
      ),
    );
  }
}
