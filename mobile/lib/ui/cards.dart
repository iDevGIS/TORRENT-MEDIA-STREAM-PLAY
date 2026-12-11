// The tiles every screen shares: the poster with its state badge (84×120 or a grid cell), the wide "continue" card,
// the list row, and the little helpers that turn a video row from the PC into words.
import 'package:material_ui/material_ui.dart';

import '../deck/deck.dart';
import 'kit.dart';
import 'pc_look.dart';
import 'pcs_sheet.dart';

/// This phone's own place in a video (`me` from the PC): position, length, watched.
class Watch {
  const Watch(this.pos, this.dur, this.done, this.at);
  final double pos, dur;
  final bool done;
  final double at;

  factory Watch.of(Map<String, dynamic> v) {
    final m = (v['me'] as Map?)?.cast<String, dynamic>() ?? const {};
    return Watch(((m['p'] as num?) ?? 0).toDouble(), ((m['d'] as num?) ?? 0).toDouble(), m['w'] == true,
        ((m['t'] as num?) ?? 0).toDouble());
  }

  bool get started => pos > 30 && dur > 0 && !done && pos < dur - 20;
  double get frac => dur > 0 ? (pos / dur).clamp(0.0, 1.0) : 0;
}

String coverOf(Deck deck, Map<String, dynamic> v) => v['cover'] == true ? deck.coverUrl(v['id'] as String) : '';
String titleOf(Map<String, dynamic> v) => (v['title'] as String?)?.isNotEmpty == true ? v['title'] as String : (v['name'] as String? ?? '');

/// Words about the file from its release name: resolution, HDR, codec, audio (the chips on Details and the player).
List<String> chipsOf(Map<String, dynamic> v) {
  final n = (v['name'] as String? ?? '').toUpperCase();
  final out = <String>[];
  final res = RegExp(r'(2160|1440|1080|720|576|480)P').firstMatch(n);
  if (res != null) out.add(res.group(1) == '2160' ? '4K' : '${res.group(1)}p');
  if (n.contains('DV') && RegExp(r'\bDV\b|DOVI|DOLBY.?VISION').hasMatch(n)) out.add('Dolby Vision');
  if (RegExp(r'HDR10\+').hasMatch(n)) {
    out.add('HDR10+');
  } else if (n.contains('HDR')) {
    out.add('HDR');
  }
  if (RegExp(r'X265|HEVC|H\.?265').hasMatch(n)) out.add('HEVC');
  if (RegExp(r'X264|AVC|H\.?264').hasMatch(n)) out.add('H.264');
  if (n.contains('AV1')) out.add('AV1');
  if (RegExp(r'ATMOS').hasMatch(n)) out.add('Atmos');
  final eps = (v['episodes'] as num?)?.toInt() ?? 0;
  if (eps > 1) out.add(countOf(v, eps));
  out.add(bytes((v['size'] as num?) ?? 0));
  return out;
}

/// The poster tile: 84×120 in rows, or any size in the grid (2:3), with the state badge and the bar along the bottom.
class PosterTile extends StatelessWidget {
  const PosterTile({super.key, required this.deck, required this.v, required this.onTap, this.width = 84, this.badge = true,
      this.status = true});
  final Deck deck;
  final Map<String, dynamic> v;
  final VoidCallback onTap;
  final double? width; // null: fill the cell
  final bool badge;
  final bool status;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final s = VState.of(context, v);
    final eps = (v['episodes'] as num?)?.toInt() ?? 0;
    final pic = AspectRatio(
      aspectRatio: 2 / 3,
      child: Container(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), boxShadow: [
          BoxShadow(color: t.dark ? const Color(0x59000000) : const Color(0x26282846), blurRadius: 18, offset: const Offset(0, 8)),
        ]),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Stack(fit: StackFit.expand, children: [
            Poster(id: v['id'] as String, cover: coverOf(deck, v), music: v['music'] == true),
            if (badge)
              Positioned(left: 5, top: 5, child: _Badge(text: s.badge, dot: s.dot)),
            if (badge && eps > 1)
              Positioned(
                right: 5,
                bottom: 8,
                child: Container(
                  height: 17,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(color: const Color(0xE0FFFFFF), borderRadius: BorderRadius.circular(9)),
                  alignment: Alignment.center,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(v['music'] == true ? '$eps' : '$eps EP', style: tx(9, w: 800, color: kInk)),
                    if (v['music'] == true) ...[const SizedBox(width: 2), const Ico('note', size: 9, color: kInk, stroke: 2.4)],
                  ]),
                ),
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Bar(s.kind == 'ready' ? (Watch.of(v).started ? Watch.of(v).frac : 1) : s.pct,
                  height: 3, track: const Color(0x40FFFFFF), color: s.kind == 'ready' && Watch.of(v).started ? null : s.bar),
            ),
          ]),
        ),
      ),
    );
    final col = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      pic,
      const SizedBox(height: 6),
      Text(titleOf(v), maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(11.5, w: 700, color: t.text)),
      if (status) Text(s.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(10.5, w: 600, color: s.ink)),
    ]);
    return Tap(onTap: onTap, label: titleOf(v), child: width == null ? col : SizedBox(width: width, child: col));
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text, required this.dot});
  final String text;
  final Color dot;

  @override
  Widget build(BuildContext context) => Container(
        height: 17,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(color: const Color(0x80080A12), borderRadius: BorderRadius.circular(9)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 5, height: 5, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
          const SizedBox(width: 3),
          Text(text, style: tx(9, w: 800, color: Colors.white)),
        ]),
      );
}

/// "Continue watching": a 150×84 frame with the time left and how far you got.
class ContinueTile extends StatelessWidget {
  const ContinueTile({super.key, required this.deck, required this.v, required this.onTap, this.width = 150, this.height = 84});
  final Deck deck;
  final Map<String, dynamic> v;
  final VoidCallback onTap;
  final double width, height;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final w = Watch.of(v);
    return Tap(
      onTap: onTap,
      label: titleOf(v),
      child: SizedBox(
        width: width,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: width,
              height: height,
              child: Stack(fit: StackFit.expand, children: [
                Poster(id: v['id'] as String, cover: coverOf(deck, v), music: v['music'] == true),
                const DecoratedBox(
                    decoration: BoxDecoration(
                        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Color(0x8C000000)], stops: [.45, 1]))),
                if (w.dur > 0)
                  Positioned(right: 6, bottom: 8, child: Text(leftText(w.pos, w.dur).replaceAll(' left', ''), style: mono(10, w: 700, color: Colors.white))),
                Positioned(left: 0, right: 0, bottom: 0, child: Bar(w.frac, height: 3, track: const Color(0x40FFFFFF))),
              ]),
            ),
          ),
          const SizedBox(height: 6),
          Text(titleOf(v), maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(12, w: 700, color: t.text)),
        ]),
      ),
    );
  }
}

/// A horizontal row of tiles that runs to the screen's edges.
class TileRow extends StatelessWidget {
  const TileRow({super.key, required this.children, this.gap = 9, this.pad = 16});
  final List<Widget> children;
  final double gap, pad;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: pad),
        physics: const BouncingScrollPhysics(),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var i = 0; i < children.length; i++) ...[if (i > 0) SizedBox(width: gap), children[i]],
        ]),
      );
}

/// The role chip ("Viewer" with an eye, "Remote" with the sliders), over a picture or on the page.
class RoleChip extends StatelessWidget {
  const RoleChip({super.key, required this.remote, this.overPicture = false, this.height = 28});
  final bool remote;
  final bool overPicture;
  final double height;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return Pill(remote ? 'Remote' : 'Viewer',
        icon: remote ? 'remote' : 'eye',
        height: height,
        bg: overPicture ? const Color(0x610A0C14) : t.glass,
        border: overPicture ? const Color(0x2EFFFFFF) : t.line,
        ink: overPicture ? Colors.white : t.accentInk);
  }
}

/// The app's logo (the PC app's icon).
class Logo extends StatelessWidget {
  const Logo({super.key, this.size = 28, this.radius = 9});
  final double size, radius;

  @override
  Widget build(BuildContext context) =>
      ClipRRect(borderRadius: BorderRadius.circular(radius), child: Image.asset('assets/logo.png', width: size, height: size));
}

/// "Direct · 18 ms" (home Wi-Fi) / "P2P · 48 ms" (from outside, straight to the PC) / "Relay · 64 ms" (from outside,
/// through the relay) / "Connecting…" / "Offline" under the PC's name.
String linkText(Deck deck) => switch (deck.status) {
      DeckStatus.online => '${switch (deck.via) { 'relay' => 'Relay', 'p2p' => 'P2P', _ => 'Direct' }}'
          '${deck.rtt == null ? '' : ' · ${deck.rtt!.inMilliseconds} ms'}',
      DeckStatus.connecting => 'Connecting…',
      DeckStatus.blocked => 'Blocked by the PC',
      _ => 'Offline · trying again',
    };

Color linkDot(Deck deck) => switch (deck.status) {
      DeckStatus.online => kDotReady,
      DeckStatus.connecting => kDotPaused,
      DeckStatus.blocked => kLive,
      _ => const Color(0xFF8A8FA3),
    };

/// The PC chip of the top bars: logo, name, the link. A tap opens "Your PCs" (switch PC, pair another).
class PcChip extends StatelessWidget {
  const PcChip({super.key, required this.deck, this.overPicture = true, this.onTap});
  final Deck deck;
  final bool overPicture;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final ink = overPicture ? Colors.white : t.text;
    return Tap(
      onTap: onTap ?? () => showPcSwitcher(context, deck),
      label: deck.pcName,
      child: Container(
        height: 38,
        padding: const EdgeInsets.fromLTRB(5, 0, 10, 0),
        decoration: BoxDecoration(
          color: overPicture ? const Color(0x610A0C14) : t.glass,
          borderRadius: BorderRadius.circular(19),
          border: Border.all(color: overPicture ? const Color(0x2EFFFFFF) : t.line),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          PcLook(icon: deck.pcIcon, color: deck.pcColor),
          const SizedBox(width: 8),
          Flexible(
              child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 150),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(deck.pcName.isEmpty ? 'Your PC' : deck.pcName,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(12.5, w: 700, color: ink, height: 1.15)),
              Row(mainAxisSize: MainAxisSize.min, children: [
                Container(width: 5, height: 5, decoration: BoxDecoration(color: linkDot(deck), shape: BoxShape.circle)),
                const SizedBox(width: 4),
                Flexible(
                    child: Text(linkText(deck), maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: tx(10, w: 500, color: ink.withValues(alpha: .85)))),
              ]),
            ]),
          )),
          // it opens "Your PCs": switch PC or pair another
          const SizedBox(width: 6),
          Ico('chevD', size: 13, color: ink.withValues(alpha: .8), stroke: 2.4),
        ]),
      ),
    );
  }
}

/// A picture header that fades into the page (the hero of Library, Details, Peers).
class FadeHero extends StatelessWidget {
  const FadeHero({super.key, required this.child, required this.height, this.fadeFrom = .55});
  final Widget child;
  final double height;
  final double fadeFrom;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return SizedBox(
      height: height,
      child: ShaderMask(
        shaderCallback: (r) => LinearGradient(
                begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: const [Colors.black, Colors.transparent], stops: [fadeFrom, 1])
            .createShader(r),
        blendMode: BlendMode.dstIn,
        child: Stack(fit: StackFit.expand, children: [
          child,
          DecoratedBox(
              decoration: BoxDecoration(
                  gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [const Color(0x6B000000), Colors.transparent, Colors.transparent, t.heroShade],
                      stops: t.dark ? const [0, .3, .45, 1] : const [0, .22, .32, .8]))),
        ]),
      ),
    );
  }
}

/// Shows the PC's error words for a failed command.
void showError(BuildContext context, String? code) =>
    toast(context, errorText(code ?? ''), icon: 'alert', grad: kWarm);

/// "12 episodes", or "100 tracks" for an album.
String countOf(Map<String, dynamic> v, int n) => v['music'] == true ? '$n tracks' : '$n episodes';

/// An episode's name: an album track's title and artist from its tags (the PC reads them), else the file name.
String epName(Map<String, dynamic> e) {
  final title = (e['title'] as String?) ?? '';
  if (title.isEmpty) return e['name'] as String? ?? '';
  final artist = (e['artist'] as String?) ?? '';
  return artist.isEmpty ? title : '$title · $artist';
}

/// An album track's own cover from the PC (its tags' picture or the folder's cover.jpg), or '' for the album's art.
String trackCoverOf(Deck deck, String id, Map<String, dynamic> e) => e['art'] == true ? deck.coverUrl('$id:${e['index']}') : '';
