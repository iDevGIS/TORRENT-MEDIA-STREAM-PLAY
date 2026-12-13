"""Draw the picture a chat app shows for a pasted Link address (og:image): link/_/card.png, 1200 x 630.

    python tools/make_link_card.py      # after changing the logo or the card's words

The same picture for every address: what a preview shows must not depend on the PC or the video (the server
knows neither). The words are in the picture too, since some chat apps show only the picture.
"""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parents[2]
WEB = ROOT / "link" / "_"
SIZE = (1200, 630)
BG = (14, 15, 23)                      # the page's own background (#0E0F17)
GLOWS = (((255, 122, 89), (230, 90), 560), ((124, 92, 255), (1010, 560), 620), ((56, 189, 248), (1130, 40), 380))


def font(name, size, weight):
    f = ImageFont.truetype(str(WEB / "fonts" / name), size)
    try:
        f.set_variation_by_axes([weight])
    except (OSError, ValueError):
        pass                            # not a variable font: its one weight will do
    return f


def main():
    card = Image.new("RGB", SIZE, BG)
    for color, (x, y), r in GLOWS:      # the page's aurora: soft lights behind everything
        glow = Image.new("RGB", SIZE, BG)
        ImageDraw.Draw(glow).ellipse((x - r // 2, y - r // 2, x + r // 2, y + r // 2), fill=color)
        glow = glow.filter(ImageFilter.GaussianBlur(150))
        card = Image.blend(card, Image.composite(glow, card, Image.new("L", SIZE, 110)), 1.0)
    d = ImageDraw.Draw(card)
    logo = Image.open(WEB / "icon-512.png").convert("RGBA").resize((104, 104), Image.LANCZOS)
    round_ = Image.new("L", (416, 416), 0)   # the icon is a full square: round its corners as the page does
    ImageDraw.Draw(round_).rounded_rectangle((0, 0, 415, 415), 96, fill=255)
    card.paste(logo, (88, 84), round_.resize((104, 104), Image.LANCZOS))
    d.text((212, 136), "TMSP Link", font=font("Sora.ttf", 40, 600), fill=(255, 255, 255), anchor="lm")
    big = font("Sora.ttf", 92, 700)
    d.text((88, 250), "Come watch", font=big, fill=(255, 255, 255))
    d.text((88, 356), "with me", font=big, fill=(255, 255, 255))
    d.text((88, 500), "Opens in your browser. Nothing to install.", font=font("Inter.ttf", 34, 500),
           fill=(200, 204, 220))
    # A play button, so it reads as "something to watch" at a glance.
    cx, cy, r = 960, 330, 118
    ring = Image.new("RGBA", SIZE, (0, 0, 0, 0))
    rd = ImageDraw.Draw(ring)
    rd.ellipse((cx - r, cy - r, cx + r, cy + r), fill=(255, 255, 255, 38), outline=(255, 255, 255, 150), width=4)
    rd.polygon(((cx - 34, cy - 54), (cx - 34, cy + 54), (cx + 58, cy)), fill=(255, 255, 255, 240))
    card = Image.alpha_composite(card.convert("RGBA"), ring).convert("RGB")
    out = WEB / "card.png"
    card.save(out, optimize=True)
    print(out, out.stat().st_size, "bytes")


if __name__ == "__main__":
    main()
