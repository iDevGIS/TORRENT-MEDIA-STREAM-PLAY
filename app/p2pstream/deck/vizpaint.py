"""The host's music visualizer, drawn again for the live room (deck/live.py, a song's picture).

This is `qml/MusicVisualizer.qml` in Python: the same levels (16 bands made 32), the same easing, the same five
looks and colours, painted with QPainter on a QImage instead of a Canvas. Change one, change both. A viewer sees
what the host sees, not something like it (ffmpeg filters could only come near: เฮีย saw the difference at once).

`Painter.step(dt, levels)` moves the levels on by `dt` seconds (`levels(t)` gives the 16 bands at a time of the
song), `Painter.paint()` gives the picture. No Qt event loop and no window: it runs on the feed's own thread.
"""
from __future__ import annotations

import math

from PySide6.QtCore import QPointF, QRectF, Qt
from PySide6.QtGui import (QBrush, QColor, QFont, QGuiApplication, QImage, QLinearGradient, QPainter, QPainterPath,
                           QPen, QRadialGradient)

MODES = ("spectrum", "waveform", "sine", "ring", "terrain")
NB = 32                # the 16 bands, interpolated
WAVE_LEN = 90          # 3 s of loudness at 30 a second
ROWS_LEN = 28          # terrain rows, one every 70 ms
RAMP = ((0.0, (139, 92, 255)), (0.34, (91, 140, 255)), (0.68, (34, 211, 238)), (1.0, (61, 220, 132)))
LEVELS_HZ = 30         # how often the host's player hands its levels on
STEP = 0.01            # the easing's own step (the host's runs every display frame)


def at(a, x: float) -> float:
    """A smooth curve through the values: x in 0..n-1 (Catmull-Rom)."""
    n = len(a)
    if not n:
        return 0.0
    x = max(0.0, min(n - 1.0, x))
    i = int(math.floor(x))
    t = x - i
    p0, p1, p2, p3 = a[max(0, i - 1)], a[i], a[min(n - 1, i + 1)], a[min(n - 1, i + 2)]
    v = 0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t * t * t)
    return max(0.0, min(1.0, v))


def mean(a, lo: int, hi: int) -> float:
    return sum(a[lo:hi]) / max(1, hi - lo)


def ease(cur: float, target: float, dt: float, up: float, down: float) -> float:
    return cur + (target - cur) * (1 - math.exp(-(up if target > cur else down) * dt))


def rgb(t: float) -> tuple[float, float, float]:
    t = max(0.0, min(1.0, t))
    i = 0
    while i < len(RAMP) - 2 and t > RAMP[i + 1][0]:
        i += 1
    a, b = RAMP[i], RAMP[i + 1]
    f = (t - a[0]) / (b[0] - a[0])
    return tuple(a[1][k] + (b[1][k] - a[1][k]) * f for k in range(3))


def hue(t: float, alpha: float, white: float = 0.0) -> QColor:
    """The palette at t (low pitch to high), `white` 0..1 mixed towards white."""
    c = rgb(t)
    return QColor(*(round(v + (255 - v) * white) for v in c), round(max(0.0, min(1.0, alpha)) * 255))


def rgba(r: int, g: int, b: int, a: float) -> QColor:
    return QColor(r, g, b, round(max(0.0, min(1.0, a)) * 255))


def ramp_gradient(x0, y0, x1, y1, alpha: float, fade_in: bool = False) -> QLinearGradient:
    g = QLinearGradient(x0, y0, x1, y1)
    for pos, _c in RAMP:
        g.setColorAt(pos, hue(pos, 0 if fade_in and pos == 0 else alpha))
    return g


def freq_u(f: float) -> float:
    """Where a frequency sits along the bands (0..1)."""
    return math.log(f / 40) / math.log(400)


class Painter:
    def __init__(self, mode: str = "spectrum", size: tuple[int, int] = (1280, 720), cover: QImage | None = None):
        self.mode = mode if mode in MODES else "spectrum"
        self.w, self.h = size
        self.cover = cover if cover is not None and not cover.isNull() else None
        self.text = QGuiApplication.instance() is not None      # fonts need the application
        self.target = [0.0] * NB
        self.shown = [0.0] * NB
        self.peak = [0.0] * NB
        self.rest = [0.0] * NB
        self.lows: list[float] = []
        self.highs: list[float] = []
        self.rows: list[list[float]] = []
        self.ref = 0.3
        self.row_clock = 0.0
        self.bass = self.mid = self.treble = 0.0
        self.phase = 0.0
        self.t = 0.0             # the song's time the levels are at
        self._levels_due = 0.0
        self._img = QImage(self.w, self.h, QImage.Format.Format_ARGB32)

    # -- levels ---------------------------------------------------------------------------------------------------------
    def levels(self, raw) -> None:
        """New levels (16 values 0..1): the target the drawing eases towards. MusicVisualizer.onBandsChanged."""
        raw = list(raw or [])
        t = [at(raw, i / (NB - 1) * (len(raw) - 1)) if raw else 0.0 for i in range(NB)]
        self.target = t
        self.lows.append(max(mean(t, 0, 11), 0.5 * mean(t, 11, 22)))
        self.highs.append(max(mean(t, 22, 32), 0.5 * mean(t, 11, 22)))
        if len(self.lows) > WAVE_LEN:
            del self.lows[0], self.highs[0]

    def _frame(self, dt: float) -> None:
        """MusicVisualizer.frame."""
        loud = max(self.target)
        self.ref = max(loud, max(0.3, self.ref - 0.05 * dt))         # auto gain: quiet music is drawn larger
        gain = max(1.0, min(3.0, 0.95 / self.ref))
        shown, peak, rest = self.shown, self.peak, self.rest
        for i in range(NB):
            v = min(1.0, self.target[i] * gain)
            shown[i] = ease(shown[i], v, dt, 28, 9)
            if shown[i] >= peak[i]:
                peak[i], rest[i] = shown[i], 0.35                    # the cap rests, then falls
            elif rest[i] > 0:
                rest[i] -= dt
            else:
                peak[i] = max(shown[i], peak[i] - 0.7 * dt)
        self.bass = ease(self.bass, mean(shown, 0, 11), dt, 18, 5)
        self.mid = ease(self.mid, mean(shown, 11, 22), dt, 18, 5)
        self.treble = ease(self.treble, mean(shown, 22, 32), dt, 18, 5)
        self.phase += dt * (0.6 + 2.2 * max(self.bass, self.mid, self.treble))
        self.row_clock += dt
        if self.row_clock >= 0.07:                                   # a terrain row every 70 ms
            self.row_clock = 0.0
            self.rows.append(list(shown))
            if len(self.rows) > ROWS_LEN:
                del self.rows[0]

    def step(self, dt: float, levels) -> None:
        """Moves on by `dt` seconds of the song; `levels(t)` = the 16 bands at t (None: not known, silence)."""
        left = dt
        while left > 1e-9:
            d = min(STEP, left)
            left -= d
            self.t += d
            self._levels_due -= d
            if self._levels_due <= 0:
                self._levels_due += 1 / LEVELS_HZ
                self.levels(levels(self.t) or [])
            self._frame(d)

    # -- the picture ----------------------------------------------------------------------------------------------------
    def paint(self) -> QImage:
        w, h = self.w, self.h
        img = self._img
        p = QPainter(img)
        try:
            p.setRenderHint(QPainter.RenderHint.Antialiasing, True)
            p.setRenderHint(QPainter.RenderHint.SmoothPixmapTransform, True)
            g = QLinearGradient(0, 0, 0, h)                          # the stage
            g.setColorAt(0, QColor("#07080D"))
            g.setColorAt(0.6, QColor("#0A0C16"))
            g.setColorAt(1, QColor("#05060A"))
            p.fillRect(0, 0, w, h, QBrush(g))
            glow = QRadialGradient(QPointF(w / 2, h / 2), max(w, h) * 0.62)      # swells with the bass
            glow.setColorAt(0, QColor.fromRgbF(0.27, 0.22, 0.67, 0.30))
            glow.setColorAt(1, QColor(0, 0, 0, 0))
            p.setOpacity(0.35 + 0.65 * self.bass)
            p.fillRect(0, 0, w, h, QBrush(glow))
            p.setOpacity(1)
            self.cw, self.ch = w - 72.0, h - 92.0
            p.translate(36, 64)
            {"waveform": self._wave, "sine": self._sine, "ring": self._ring,
             "terrain": self._terrain}.get(self.mode, self._bars)(p)
        finally:
            p.end()
        return img

    def _pen(self, brush, width: float, cap=Qt.PenCapStyle.FlatCap) -> QPen:
        pen = QPen(QBrush(brush) if not isinstance(brush, QColor) else brush, width)
        pen.setCapStyle(cap)
        pen.setJoinStyle(Qt.PenJoinStyle.MiterJoin)
        return pen

    def _say(self, p: QPainter, text: str, x: float, y: float, align: str, color: QColor, px: int, mono: bool) -> None:
        if not self.text:
            return
        f = QFont()
        f.setFamilies(["Cascadia Mono", "Consolas", "monospace"] if mono else ["Segoe UI", "sans-serif"])
        f.setPixelSize(px)
        p.setFont(f)
        p.setPen(color)
        wide = p.fontMetrics().horizontalAdvance(text)
        p.drawText(QPointF(x - (wide / 2 if align == "center" else wide if align == "right" else 0), y), text)

    def _axis(self, p: QPainter, y: float, x0: float, w: float) -> None:
        for f, name in ((40, "40"), (150, "150"), (600, "600"), (2500, "2.5k"), (16000, "16k")):
            x = x0 + freq_u(f) * w
            self._say(p, name, max(12.0, min(self.cw - 12, x)), y, "center", rgba(156, 164, 179, 0.75), 11, True)

    @staticmethod
    def _curve(path: QPainterPath, pts, joined: bool = False) -> None:
        """A smooth line through points, through the midpoints (no corners)."""
        if joined:
            path.lineTo(*pts[0])
        else:
            path.moveTo(*pts[0])
        for i in range(1, len(pts) - 1):
            path.quadTo(pts[i][0], pts[i][1], (pts[i][0] + pts[i + 1][0]) / 2, (pts[i][1] + pts[i + 1][1]) / 2)
        path.lineTo(*pts[-1])

    def _bars(self, p: QPainter) -> None:
        cw, ch, n = self.cw, self.ch, NB
        base = ch * 0.86
        room = base - ch * 0.04
        slot = cw / n
        bw = slot * 0.74
        r = min(bw / 2, 5)
        p.setPen(Qt.PenStyle.NoPen)
        for step in range(2):                    # a glow under the tops, then the bars
            for i in range(n):
                t = i / (n - 1)
                x = i * slot + (slot - bw) / 2
                h = max(3.0, self.shown[i] * room)
                top = base - h
                if step == 0:
                    if h < 12:
                        continue
                    g = QRadialGradient(QPointF(x + bw / 2, top + 4), bw * 1.3)
                    g.setColorAt(0, hue(t, 0.30))
                    g.setColorAt(1, hue(t, 0))
                    p.fillRect(QRectF(x - bw, top - bw, bw * 3, bw * 2.6), QBrush(g))
                    continue
                g = QLinearGradient(0, base, 0, top)
                g.setColorAt(0, hue(t, 0.22))
                g.setColorAt(0.7, hue(t, 0.72))
                g.setColorAt(1, hue(t, 1, 0.45))
                path = QPainterPath()
                path.moveTo(x, base)
                path.lineTo(x, top + r)
                path.arcTo(QRectF(x, top, 2 * r, 2 * r), 180, -90)
                path.lineTo(x + bw - r, top)
                path.arcTo(QRectF(x + bw - 2 * r, top, 2 * r, 2 * r), 90, -90)
                path.lineTo(x + bw, base)
                path.closeSubpath()
                p.fillPath(path, QBrush(g))
                pk = base - self.peak[i] * room - 6
                p.fillRect(QRectF(x, pk, bw, 2), hue(t, 0.95, 0.55))
        self._axis(p, ch - 4, slot / 2, cw - slot)

    def _wave(self, p: QPainter) -> None:
        cw, ch = self.cw, self.ch
        lows, highs, n = self.lows, self.highs, WAVE_LEN
        mid = ch * 0.48
        if len(lows) < 3:
            return
        top = max(0.3, max(lows), max(highs))
        amp = ch * 0.42 * max(1.0, min(3.0, 0.92 / top))

        def sm(a, i):                            # 1-2-1 smoothing
            return (2 * a[i] + (a[i - 1] if i > 0 else a[i]) + (a[i + 1] if i + 1 < len(a) else a[i])) / 4
        x0 = cw - (len(lows) - 1) / (n - 1) * cw
        up, dn = [], []
        for i in range(len(lows)):
            x = x0 + i / (n - 1) * cw
            up.append((x, mid - min(1.05, sm(lows, i)) * amp))
            dn.append((x, mid + min(1.05, sm(highs, i)) * amp))
        for side in (up, dn):
            path = QPainterPath()
            path.moveTo(side[0][0], mid)
            self._curve(path, side, True)
            path.lineTo(side[-1][0], mid)
            path.closeSubpath()
            p.fillPath(path, QBrush(ramp_gradient(0, 0, cw, 0, 0.32, True)))
            for width, alpha in ((6, 0.12), (3, 0.25), (1.5, 1)):            # glow, then the edge
                line = QPainterPath()
                self._curve(line, side)
                p.strokePath(line, self._pen(ramp_gradient(0, 0, cw, 0, alpha, True), width))
        p.fillRect(QRectF(0, mid - 0.5, cw, 1), rgba(255, 255, 255, 0.08))
        for width, alpha in ((10, 0.10), (5, 0.22), (2, 1)):                 # "now", glowing
            p.fillRect(QRectF(cw - width / 2 - 1, mid - amp * 0.9, width, amp * 1.8), hue(1, alpha))
        self._say(p, "-3 s", 0, ch - 4, "left", rgba(156, 164, 179, 0.75), 11, True)
        self._say(p, "0", cw, ch - 4, "right", rgba(156, 164, 179, 0.75), 11, True)

    def _sine(self, p: QPainter) -> None:
        cw, ch, ph = self.cw, self.ch, self.phase
        cx, horizon = cw / 2, ch * 0.56
        # the floor: lines to a vanishing point, rows drifting towards the eye
        for i in range(-14, 15):
            p.setPen(self._pen(rgba(34, 211, 238, 0.16 - abs(i) * 0.008), 1))
            p.drawLine(QPointF(cx + i * cw * 0.01, horizon), QPointF(cx + i * cw * 0.14, ch))
        for j in range(12):
            t = (j + (ph * 0.5) % 1) / 12
            y = horizon + (ch - horizon) * t * t
            p.setPen(self._pen(rgba(34, 211, 238, 0.03 + 0.16 * t), 1))
            p.drawLine(QPointF(cx - cw * (0.12 + 0.5 * t), y), QPointF(cx + cw * (0.12 + 0.5 * t), y))
        # specks in layers that brighten with the music
        loud = max(self.bass, self.mid, self.treble)
        p.setPen(Qt.PenStyle.NoPen)
        for k in range(60):
            layer = k % 6
            sx = ((k * 97.13 + ph * (2 + layer) * 3) % 1000) / 1000 * cw
            sy = (k * 61.7 % 1000) / 1000 * horizon * 0.95
            a = 0.08 + 0.10 * layer / 5 + 0.5 * loud * (0.5 + 0.5 * math.sin(ph * 3 + k))
            p.fillRect(QRectF(sx, sy, 1 + layer / 3, 1 + layer / 3), rgba(170, 185, 255, a))
        cy = horizon - ch * 0.10
        steps = max(120, min(260, round(cw / 4)))
        lines = ((self.bass, 1.6, 1, 0.0), (self.mid, 3.1, -1.7, 0.5), (self.treble, 5.3, 2.6, 1.0))

        def wave(u, pp, k):
            fade = math.sin(math.pi * u) ** 2
            x = u * k * 2 * math.pi
            return fade * (0.78 * math.sin(x + pp) + 0.22 * math.sin(2.3 * x - 1.4 * pp))
        # hair lines around them first, slow and faint
        for j in range(12):
            ln = lines[j % 3]
            amp = ch * 0.26 * (0.06 + ln[0]) * (0.35 + 0.05 * j)
            pp = ph * (0.7 + 0.14 * j) * (-1 if j % 2 else 1) + j
            path = QPainterPath()
            for i in range(steps + 1):
                u = i / steps
                y = cy + amp * wave(u, pp, ln[1] * (0.8 + 0.04 * j))
                if i == 0:
                    path.moveTo(u * cw, y)
                else:
                    path.lineTo(u * cw, y)
            p.strokePath(path, self._pen(hue(ln[3], 0.18), 0.6 + (j % 3) * 0.2))
        for ln in lines:
            for twin in (True, False):
                amp = ch * 0.30 * (0.08 + ln[0]) * (0.55 if twin else 1)
                pp = -ph * ln[2] * 0.6 if twin else ph * ln[2]
                pts = [(i / steps * cw, cy + amp * wave(i / steps, pp, ln[1])) for i in range(steps + 1)]
                if not twin:                     # a 10 % fill to the middle line
                    fill = QPainterPath()
                    fill.moveTo(0, cy)
                    for q in pts:
                        fill.lineTo(*q)
                    fill.lineTo(cw, cy)
                    fill.closeSubpath()
                    p.fillPath(fill, hue(ln[3], 0.10))
                path = QPainterPath()
                path.moveTo(*pts[0])
                for q in pts[1:]:
                    path.lineTo(*q)
                for width, alpha in (((1, 0.35),) if twin else ((7, 0.10), (3.5, 0.22), (2, 1))):
                    p.strokePath(path, self._pen(hue(ln[3], alpha), width))
        # the legend
        lx = cx - 120
        for i, name in enumerate(("Bass", "Mid", "Treble")):
            p.setPen(Qt.PenStyle.NoPen)
            p.setBrush(hue(lines[i][3], 1))
            p.drawEllipse(QPointF(lx, ch - 8), 4, 4)
            p.setBrush(Qt.BrushStyle.NoBrush)
            self._say(p, name, lx + 10, ch - 4, "left", rgba(200, 206, 220, 0.85), 12, False)
            lx += 90

    def _ring(self, p: QPainter) -> None:
        cw, ch = self.cw, self.ch
        cx, cy, half = cw / 2, ch * 0.5, min(cw, ch) / 2
        big = half * (0.36 + 0.07 * self.bass)
        n, rot = 64, self.phase * 0.08
        p.setBrush(Qt.BrushStyle.NoBrush)
        for k in range(3):                       # faint rings going outwards
            f = (self.phase * 0.25 + k / 3) % 1
            p.setPen(self._pen(rgba(91, 140, 255, 0.16 * (1 - f)), 1.2))
            rr = big + f * half * 0.7
            p.drawEllipse(QPointF(cx, cy), rr, rr)
        for step in range(2):
            for i in range(n):
                m = i / (n / 2 - 1) if i < n / 2 else (n - 1 - i) / (n / 2 - 1)      # bass at the top, mirrored
                v = at(self.shown, m * (NB - 1))
                ln = 4 + v * half * 0.55
                a = rot - math.pi / 2 + (i + 0.5) / n * 2 * math.pi
                ca, sa, r0 = math.cos(a), math.sin(a), big + 10
                width = max(2.5, 2 * math.pi * big / n * 0.42) if step else max(8.0, 2 * math.pi * big / n * 0.9)
                p.setPen(self._pen(hue(m, 0.95 if step else 0.18), width, Qt.PenCapStyle.RoundCap))
                p.drawLine(QPointF(cx + ca * r0, cy + sa * r0), QPointF(cx + ca * (r0 + ln), cy + sa * (r0 + ln)))
                if step:
                    p.setPen(Qt.PenStyle.NoPen)
                    p.setBrush(hue(m, 0.8, 0.4))
                    p.drawEllipse(QPointF(cx + ca * (r0 + ln + 9), cy + sa * (r0 + ln + 9)), 2, 2)
                    p.setBrush(Qt.BrushStyle.NoBrush)
        g = QRadialGradient(QPointF(cx, cy), big)
        g.setColorAt(0, rgba(139, 92, 255, 0.25 + 0.5 * self.bass))
        g.setColorAt(0.7, rgba(40, 40, 110, 0.85))
        g.setColorAt(1, rgba(14, 16, 40, 0.95))
        p.setPen(Qt.PenStyle.NoPen)
        p.setBrush(QBrush(g))
        p.drawEllipse(QPointF(cx, cy), big, big)
        p.setBrush(Qt.BrushStyle.NoBrush)
        if self.cover is not None:
            # the cover in the heart, cropped square, beating with it; darker at the edge so the rim stays crisp
            iw, ih = self.cover.width(), self.cover.height()
            side = min(iw, ih)
            p.save()
            clip = QPainterPath()
            clip.addEllipse(QPointF(cx, cy), big, big)
            p.setClipPath(clip)
            p.drawImage(QRectF(cx - big, cy - big, 2 * big, 2 * big), self.cover,
                        QRectF((iw - side) / 2, (ih - side) / 2, side, side))
            v = QRadialGradient(QPointF(cx, cy), big)
            v.setColorAt(0, rgba(14, 16, 40, 0))
            v.setColorAt(0.55, rgba(14, 16, 40, 0))
            v.setColorAt(1, rgba(14, 16, 40, 0.55 - 0.25 * self.bass))
            p.fillRect(QRectF(cx - big, cy - big, 2 * big, 2 * big), QBrush(v))
            p.restore()
        for width, alpha in ((7, 0.18), (1.8, 1)):               # the rim: a glow, then sharp
            p.setPen(self._pen(ramp_gradient(cx - big, cy - big, cx + big, cy + big, alpha), width))
            p.drawEllipse(QPointF(cx, cy), big, big)

    def _terrain(self, p: QPainter) -> None:
        cw, ch = self.cw, self.ch
        rows, n = self.rows, len(self.rows)
        if not n:
            return
        near, far, pts = ch * 0.92, ch * 0.10, 64
        for j in range(n):                       # far to near; each row hides what is behind it
            d = (n - 1 - j) / max(1, ROWS_LEN - 1)
            sc = 1 - 0.58 * d
            y0 = near - (near - far) * (1 - (1 - d) ** 1.6)
            row = rows[j]
            line = [(cw / 2 + (i / pts - 0.5) * 1.04 * cw * sc * 0.96, y0 - at(row, i / pts * (NB - 1)) * 0.5 * ch * sc)
                    for i in range(pts + 1)]
            path = QPainterPath()
            path.moveTo(line[0][0], y0 + 1)
            self._curve(path, line, True)
            path.lineTo(line[pts][0], y0 + 1)
            path.closeSubpath()
            p.fillPath(path, QColor("#080A12"))
            edge = QPainterPath()
            self._curve(edge, line)
            p.strokePath(edge, self._pen(ramp_gradient(line[0][0], 0, line[pts][0], 0, (1 - d) ** 1.2), 2 if d == 0 else 1.3))
        self._axis(p, ch - 4, cw * 0.02, cw * 0.96)
