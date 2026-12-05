"""App icon concepts (SVG Tiny friendly: gradients + opacity only, no filters, so Qt renders them too)."""

SQ = '<rect width="64" height="64" rx="15" fill="url(#{id})"/>'
PLAY = "M23.5 18.6C23.5 15.9 26.4 14.3 28.7 15.7L46.6 29.5C48.6 30.8 48.6 33.2 46.6 34.5L28.7 48.3C26.4 49.7 23.5 48.1 23.5 45.4Z"


def lin(id, stops, x1=0, y1=0, x2=1, y2=1):
    s = "".join(f'<stop offset="{o}" stop-color="{c}"' + (f' stop-opacity="{a}"' if a != 1 else "") + "/>" for o, c, a in stops)
    return f'<linearGradient id="{id}" x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}">{s}</linearGradient>'


def rad(id, cx, cy, r, color, a=1.0):
    return (f'<radialGradient id="{id}" cx="{cx}" cy="{cy}" r="{r}"><stop offset="0" stop-color="{color}" stop-opacity="{a}"/>'
            f'<stop offset="1" stop-color="{color}" stop-opacity="0"/></radialGradient>')


GLASS = ('<rect width="64" height="64" rx="15" fill="url(#gl)"/>'
         '<rect x=".75" y=".75" width="62.5" height="62.5" rx="14.3" fill="none" stroke="#fff" stroke-opacity=".14" stroke-width="1.5"/>')
GLASS_DEF = lin("gl", [(0, "#fff", .22), (.45, "#fff", 0), (1, "#fff", 0)], 0, 0, 0, 1)


def aurora():
    d = (lin("bg", [(0, "#0E1030", 1), (1, "#170B33", 1)]) + rad("b1", .18, .2, .75, "#7C3AED", .95)
         + rad("b2", .9, .85, .7, "#06B6D4", .9) + rad("b3", .95, .05, .5, "#EC4899", .75)
         + lin("pl", [(0, "#FFFFFF", 1), (1, "#DCE3FF", 1)], 0, 0, 1, 1) + GLASS_DEF)
    body = (SQ.format(id="bg") + '<rect width="64" height="64" rx="15" fill="url(#b1)"/>'
            '<rect width="64" height="64" rx="15" fill="url(#b2)"/><rect width="64" height="64" rx="15" fill="url(#b3)"/>'
            f'<path d="{PLAY}" fill="#fff" fill-opacity=".18" transform="translate(36.4 32) scale(1.2) translate(-36.4 -32)"/>'
            f'<path d="{PLAY}" fill="url(#pl)"/>' + GLASS)
    return d, body


def orbit():
    d = (lin("bg", [(0, "#151A33", 1), (1, "#07080F", 1)]) + lin("ring", [(0, "#22D3EE", 1), (.5, "#8B5CF6", 1), (1, "#F472B6", 1)])
         + lin("pl", [(0, "#FFFFFF", 1), (1, "#C7D2FE", 1)], 0, 0, 1, 1) + rad("gw", .5, .5, .5, "#8B5CF6", .45) + GLASS_DEF)
    body = (SQ.format(id="bg") + '<circle cx="32" cy="32" r="26" fill="url(#gw)"/>'
            '<circle cx="32" cy="32" r="20.5" fill="none" stroke="#fff" stroke-opacity=".08" stroke-width="4.5"/>'
            # arriving pieces: a dashed, gradient ring that is 3/4 complete
            '<circle cx="32" cy="32" r="20.5" fill="none" stroke="url(#ring)" stroke-width="4.5" stroke-linecap="round" '
            'stroke-dasharray="14.5 4.6 14.5 4.6 14.5 4.6 14.5 4.6 14.5 4.6 0 200" transform="rotate(-90 32 32)"/>'
            f'<path d="{PLAY}" fill="url(#pl)" transform="translate(32 32) scale(.6) translate(-34 -32)"/>' + GLASS)
    return d, body


def mosaic():
    # the play triangle built from torrent pieces; the last column is still arriving
    d = (lin("bg", [(0, "#6366F1", 1), (1, "#4C1D95", 1)]) + rad("hl", .25, .15, .9, "#A5B4FC", .55) + GLASS_DEF)
    cells = []
    step, size = 4.6, 3.8
    # symmetric rows around y=32; triangle (19,13)-(51,32)-(19,51)
    for c in range(8):
        cx = 21.5 + c * step
        half = 19 * (1 - (cx - 19) / 32)
        for r in range(-4, 5):
            cy = 32 + r * step
            if abs(cy - 32) <= half - 0.2:
                a = 1 if c < 4 else (.75 if c == 4 else (.5 if c == 5 else .3))
                if c == 4 and r % 2:
                    a = 1
                cells.append(f'<rect x="{cx - size / 2:.2f}" y="{cy - size / 2:.2f}" width="{size}" height="{size}" rx="1.1" fill="#fff" fill-opacity="{a}"/>')
    body = SQ.format(id="bg") + '<rect width="64" height="64" rx="15" fill="url(#hl)"/>' + "".join(cells) + GLASS
    return d, body


def stream():
    d = (lin("bg", [(0, "#0B1220", 1), (1, "#05060B", 1)]) + lin("pl", [(0, "#22D3EE", 1), (.55, "#818CF8", 1), (1, "#E879F9", 1)], 0, 0, 1, 1)
         + lin("ln", [(0, "#22D3EE", 0), (1, "#22D3EE", 1)], 0, 0, 1, 0) + rad("gw", .62, .5, .45, "#818CF8", .5) + GLASS_DEF)
    body = (SQ.format(id="bg") + '<rect width="64" height="64" rx="15" fill="url(#gw)"/>'
            '<path d="M9 24.5H20M6 32H19M10 39.5H20" stroke="url(#ln)" stroke-width="3.6" stroke-linecap="round"/>'
            f'<path d="{PLAY}" fill="url(#pl)" transform="translate(4 0)"/>' + GLASS)
    return d, body


def hexmesh():
    d = (lin("bg", [(0, "#1E1B4B", 1), (1, "#0B0A1F", 1)]) + lin("edge", [(0, "#22D3EE", 1), (.5, "#A78BFA", 1), (1, "#F472B6", 1)])
         + lin("nd", [(0, "#FFFFFF", 1), (1, "#C4B5FD", 1)]) + rad("gw", .5, .45, .55, "#7C3AED", .55))
    hexp = "M32 3.5 56.7 17.75v28.5L32 60.5 7.3 46.25v-28.5Z"
    body = (f'<path d="{hexp}" fill="url(#bg)" stroke="url(#edge)" stroke-width="3" stroke-linejoin="round"/>'
            f'<path d="{hexp}" fill="url(#gw)"/>'
            # mesh lines between nodes
            '<path d="M24 20 44 32 24 44Z M24 20 32 32 24 44 M32 32H44" fill="none" stroke="#fff" stroke-opacity=".55" stroke-width="2" stroke-linejoin="round"/>'
            '<path d="M24 20 44 32 24 44Z" fill="#fff" fill-opacity=".12"/>'
            '<circle cx="24" cy="20" r="4.2" fill="url(#nd)"/><circle cx="44" cy="32" r="4.2" fill="url(#nd)"/>'
            '<circle cx="24" cy="44" r="4.2" fill="url(#nd)"/><circle cx="32" cy="32" r="3" fill="#22D3EE"/>')
    return d, body


def neon():
    d = (lin("bg", [(0, "#111427", 1), (1, "#06070D", 1)]) + lin("ne", [(0, "#22D3EE", 1), (1, "#C084FC", 1)], 0, 0, 1, 1) + GLASS_DEF)
    tri = "M23.5 16.5 L48.5 32 L23.5 47.5 Z"
    nodes = "".join(f'<circle cx="{x}" cy="{y}" r="{r}" fill="{f}" {o}/>' for x, y in ((23.5, 16.5), (48.5, 32), (23.5, 47.5))
                    for r, f, o in ((10, "url(#ne)", 'fill-opacity=".14"'), (6.2, "url(#ne)", ""), (2.6, "#fff", "")))
    body = (SQ.format(id="bg")
            + f'<path d="{tri}" fill="none" stroke="url(#ne)" stroke-opacity=".18" stroke-width="11" stroke-linejoin="round"/>'
            + f'<path d="{tri}" fill="url(#ne)" fill-opacity=".16" stroke="url(#ne)" stroke-width="4" stroke-linejoin="round"/>'
            + nodes + GLASS)
    return d, body


CONCEPTS = [
    ("aurora", "Aurora", "Glass tile with a violet / cyan / pink aurora and a clean white play button. Premium, calm.", aurora),
    ("orbit", "Orbit", "Play button inside a ring of pieces that are still arriving: a download that you can already watch.", orbit),
    ("mosaic", "Mosaic", "The play button is built from torrent pieces; the last column is still coming in.", mosaic),
    ("stream", "Stream", "Gradient play button with speed lines: instant streaming. Reads well at 16 px.", stream),
    ("hex", "Hex Mesh", "Hexagon badge with a holographic edge; the play button is a mesh of peers.", hexmesh),
    ("neon", "Neon Peers", "Today's peer-triangle play button, redone in neon on dark glass.", neon),
]


def svg(fn):
    d, body = fn()
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64"><defs>{d}</defs>{body}</svg>'


# --- Orbit × Hex Mesh hybrids -------------------------------------------------------
HEX = "M32 3.5 56.7 17.75v28.5L32 60.5 7.3 46.25v-28.5Z"   # side 28.5, perimeter 171
RING_GRAD = [(0, "#22D3EE", 1), (.5, "#8B5CF6", 1), (1, "#F472B6", 1)]


def mesh_play(scale=1.0, cx=32, cy=32, node=4.2):
    """E's peer-mesh play button, scaled about (cx, cy)."""
    def p(x, y):
        return cx + (x - 32) * scale, cy + (y - 32) * scale
    a, b, c, m = p(24, 20), p(44, 32), p(24, 44), p(32, 32)
    w = 2 * max(scale, .75)
    return (f'<path d="M{a[0]:.2f} {a[1]:.2f} {b[0]:.2f} {b[1]:.2f} {c[0]:.2f} {c[1]:.2f}Z" fill="#fff" fill-opacity=".12"/>'
            f'<path d="M{a[0]:.2f} {a[1]:.2f} {b[0]:.2f} {b[1]:.2f} {c[0]:.2f} {c[1]:.2f}Z M{a[0]:.2f} {a[1]:.2f} {m[0]:.2f} {m[1]:.2f} {c[0]:.2f} {c[1]:.2f} '
            f'M{m[0]:.2f} {m[1]:.2f}H{b[0]:.2f}" fill="none" stroke="#fff" stroke-opacity=".55" stroke-width="{w:.2f}" stroke-linejoin="round"/>'
            + "".join(f'<circle cx="{x:.2f}" cy="{y:.2f}" r="{node * scale:.2f}" fill="url(#nd)"/>' for x, y in (a, b, c))
            + f'<circle cx="{m[0]:.2f}" cy="{m[1]:.2f}" r="{3 * scale:.2f}" fill="#22D3EE"/>')


def hex_orbit():
    """Hex badge (E) holding B's ring of arriving pieces around a white play."""
    d = (lin("bg", [(0, "#1E1B4B", 1), (1, "#0B0A1F", 1)]) + lin("edge", RING_GRAD) + lin("ring", RING_GRAD)
         + lin("pl", [(0, "#FFFFFF", 1), (1, "#C7D2FE", 1)], 0, 0, 1, 1) + rad("gw", .5, .5, .5, "#7C3AED", .55))
    body = (f'<path d="{HEX}" fill="url(#bg)" stroke="url(#edge)" stroke-width="3" stroke-linejoin="round"/>'
            f'<path d="{HEX}" fill="url(#gw)"/>'
            '<circle cx="32" cy="32" r="16" fill="none" stroke="#fff" stroke-opacity=".09" stroke-width="4"/>'
            '<circle cx="32" cy="32" r="16" fill="none" stroke="url(#ring)" stroke-width="4" stroke-linecap="round" '
            'stroke-dasharray="11 3.6 11 3.6 11 3.6 11 3.6 11 3.6 0 200" transform="rotate(-90 32 32)"/>'
            f'<path d="{PLAY}" fill="url(#pl)" transform="translate(32 32) scale(.46) translate(-34.5 -32)"/>')
    return d, body


def orbit_mesh():
    """B's dark tile and ring of pieces, with E's peer-mesh play inside."""
    d = (lin("bg", [(0, "#151A33", 1), (1, "#07080F", 1)]) + lin("ring", RING_GRAD)
         + lin("nd", [(0, "#FFFFFF", 1), (1, "#C4B5FD", 1)]) + rad("gw", .5, .5, .5, "#8B5CF6", .45) + GLASS_DEF)
    body = (SQ.format(id="bg") + '<circle cx="32" cy="32" r="26" fill="url(#gw)"/>'
            '<circle cx="32" cy="32" r="20.5" fill="none" stroke="#fff" stroke-opacity=".08" stroke-width="4.5"/>'
            '<circle cx="32" cy="32" r="20.5" fill="none" stroke="url(#ring)" stroke-width="4.5" stroke-linecap="round" '
            'stroke-dasharray="14.5 4.6 14.5 4.6 14.5 4.6 14.5 4.6 14.5 4.6 0 200" transform="rotate(-90 32 32)"/>'
            + mesh_play(.62, 33, 32, 5) + GLASS)
    return d, body


def hex_pieces():
    """The hex edge itself is the download: 9 of 12 pieces in, the rest still faint. Mesh play inside."""
    d = (lin("bg", [(0, "#1E1B4B", 1), (1, "#0B0A1F", 1)]) + lin("edge", RING_GRAD)
         + lin("nd", [(0, "#FFFFFF", 1), (1, "#C4B5FD", 1)]) + rad("gw", .5, .45, .55, "#7C3AED", .55))
    body = (f'<path d="{HEX}" fill="url(#bg)"/><path d="{HEX}" fill="url(#gw)"/>'
            f'<path d="{HEX}" fill="none" stroke="#fff" stroke-opacity=".12" stroke-width="3.6" stroke-linejoin="round"/>'
            f'<path d="{HEX}" fill="none" stroke="url(#edge)" stroke-width="3.6" stroke-linecap="butt" stroke-linejoin="round" '
            'stroke-dasharray="11.25 3 11.25 3 11.25 3 11.25 3 11.25 3 11.25 3 11.25 3 11.25 3 11.25 3 0 200"/>'
            + mesh_play(.9, 33, 32, 4.4))
    return d, body


HYBRIDS = [
    ("hexorbit", "Hex Orbit", "Hex badge with a holographic edge; inside, the ring of arriving pieces around a white play button.", hex_orbit),
    ("orbitmesh", "Orbit Mesh", "Orbit's dark tile and ring of pieces; the play button inside is the peer mesh.", orbit_mesh),
    ("hexpieces", "Hex Pieces", "The hexagon's edge is the download (9 of 12 pieces in); the peer-mesh play button sits inside.", hex_pieces),
]


NODE_COLORS = ["#22D3EE", "#60A5FA", "#A78BFA", "#C084FC", "#F472B6", "#F9A8D4"]


def _ring_nodes(r=17.5, rot=-90):
    import math
    # same directions as the hexagon's corners, so the mesh echoes the badge
    return [(32 + r * math.cos(math.radians(rot + 60 * k)), 32 + r * math.sin(math.radians(rot + 60 * k))) for k in range(6)]


def _hex_badge():
    d = (lin("bg", [(0, "#1E1B4B", 1), (1, "#0B0A1F", 1)]) + lin("edge", RING_GRAD) + lin("ring", RING_GRAD)
         + lin("pl", [(0, "#FFFFFF", 1), (1, "#C7D2FE", 1)], 0, 0, 1, 1) + rad("gw", .5, .5, .5, "#7C3AED", .55))
    body = (f'<path d="{HEX}" fill="url(#bg)" stroke="url(#edge)" stroke-width="3" stroke-linejoin="round"/>'
            f'<path d="{HEX}" fill="url(#gw)"/>')
    return d, body


def _mesh(dim=()):
    n = _ring_nodes()
    out = []
    # star chords (every second node) behind, then the outer ring of links
    for i in range(6):
        a, b = n[i], n[(i + 2) % 6]
        op = .10 if (i in dim or (i + 2) % 6 in dim) else .22
        out.append(f'<path d="M{a[0]:.2f} {a[1]:.2f}L{b[0]:.2f} {b[1]:.2f}" stroke="#fff" stroke-opacity="{op}" stroke-width="1.4"/>')
    for i in range(6):
        a, b = n[i], n[(i + 1) % 6]
        if i in dim or (i + 1) % 6 in dim:
            out.append(f'<path d="M{a[0]:.2f} {a[1]:.2f}L{b[0]:.2f} {b[1]:.2f}" stroke="url(#ring)" stroke-opacity=".45" '
                       'stroke-width="2.2" stroke-dasharray="2.2 2.4" stroke-linecap="round"/>')
        else:
            out.append(f'<path d="M{a[0]:.2f} {a[1]:.2f}L{b[0]:.2f} {b[1]:.2f}" stroke="url(#ring)" stroke-width="2.6" stroke-linecap="round"/>')
    for i, (x, y) in enumerate(n):
        if i in dim:
            out.append(f'<circle cx="{x:.2f}" cy="{y:.2f}" r="3.2" fill="none" stroke="{NODE_COLORS[i]}" stroke-opacity=".7" stroke-width="1.6"/>')
        else:
            out.append(f'<circle cx="{x:.2f}" cy="{y:.2f}" r="6" fill="{NODE_COLORS[i]}" fill-opacity=".18"/>'
                       f'<circle cx="{x:.2f}" cy="{y:.2f}" r="3.9" fill="{NODE_COLORS[i]}"/>'
                       f'<circle cx="{x:.2f}" cy="{y:.2f}" r="1.5" fill="#fff"/>')
    return "".join(out)


def hex_orbit_mesh():
    """Hex Orbit with the ring replaced by a mesh of six peers around the white play."""
    d, body = _hex_badge()
    return d, body + _mesh() + f'<path d="{PLAY}" fill="url(#pl)" transform="translate(32 32) scale(.4) translate(-34.5 -32)"/>'


def hex_orbit_join():
    """Same mesh, but two peers are still joining (hollow nodes, dotted links)."""
    d, body = _hex_badge()
    return d, body + _mesh(dim=(1, 2)) + f'<path d="{PLAY}" fill="url(#pl)" transform="translate(32 32) scale(.4) translate(-34.5 -32)"/>'


def _mesh2(dim=(), r=16.5, rot=0, chords=False, spokes=True):
    n = _ring_nodes(r, rot)
    out = []
    if spokes:  # each peer feeds the player
        for i, (x, y) in enumerate(n):
            out.append(f'<path d="M{x:.2f} {y:.2f}L{32 + (x - 32) * .55:.2f} {32 + (y - 32) * .55:.2f}" stroke="{NODE_COLORS[i]}" '
                       f'stroke-opacity="{.25 if i in dim else .6}" stroke-width="1.6" stroke-linecap="round"/>')
    for i in range(6):
        a, b = n[i], n[(i + 1) % 6]
        if i in dim or (i + 1) % 6 in dim:
            out.append(f'<path d="M{a[0]:.2f} {a[1]:.2f}L{b[0]:.2f} {b[1]:.2f}" stroke="url(#ring)" stroke-opacity=".45" '
                       'stroke-width="1.8" stroke-dasharray="1.8 2.4" stroke-linecap="round"/>')
        else:
            out.append(f'<path d="M{a[0]:.2f} {a[1]:.2f}L{b[0]:.2f} {b[1]:.2f}" stroke="url(#ring)" stroke-opacity=".85" stroke-width="2" stroke-linecap="round"/>')
    for i, (x, y) in enumerate(n):
        if i in dim:
            out.append(f'<circle cx="{x:.2f}" cy="{y:.2f}" r="2.9" fill="#1E1B4B" stroke="{NODE_COLORS[i]}" stroke-opacity=".8" stroke-width="1.5"/>')
        else:
            out.append(f'<circle cx="{x:.2f}" cy="{y:.2f}" r="5.6" fill="{NODE_COLORS[i]}" fill-opacity=".2"/>'
                       f'<circle cx="{x:.2f}" cy="{y:.2f}" r="3.6" fill="{NODE_COLORS[i]}"/>'
                       f'<circle cx="{x:.2f}" cy="{y:.2f}" r="1.3" fill="#fff"/>')
    return "".join(out)


PLAY_SMALL = f'<path d="{PLAY}" fill="url(#pl)" transform="translate(32 32) scale(.42) translate(-34.5 -32)"/>'


def hex_peers():
    """Peers sit facing the hex's flat sides and each one feeds the play button."""
    d, body = _hex_badge()
    return d, body + '<circle cx="32" cy="32" r="9.5" fill="#fff" fill-opacity=".08"/>' + _mesh2() + PLAY_SMALL


def hex_peers_join():
    d, body = _hex_badge()
    return d, body + '<circle cx="32" cy="32" r="9.5" fill="#fff" fill-opacity=".08"/>' + _mesh2(dim=(5, 0)) + PLAY_SMALL


MESH_RING = [
    ("hexorbit", "Hex Orbit (now)", "Ring of arriving pieces.", hex_orbit),
    ("hexmeshring", "Hex Orbit Mesh", "Six peers around the play button, all linked: the ring is now a mesh.", hex_orbit_mesh),
    ("hexjoin", "Hex Orbit Mesh · joining", "Same mesh; two peers are still joining (hollow, dotted links).", hex_orbit_join),
    ("hexpeers", "Hex Peers", "Peers face the hexagon's flat sides and each one feeds the play button.", hex_peers),
    ("hexpeersjoin", "Hex Peers · joining", "Same, with two peers still joining.", hex_peers_join),
]


def mesh_play_center(scale=1.0, cx=32, cy=32, node=4.2, k=1.0, spokes=False, relief=False):
    """E's peer mesh, but the centre hub is a cyan play button (k = play size factor)."""
    def p(x, y):
        return cx + (x - 32) * scale, cy + (y - 32) * scale
    a, b, c = p(24, 20), p(44, 32), p(24, 44)
    gx = (a[0] * 2 + b[0]) / 3  # centroid of the mesh triangle
    w = 2 * max(scale, .75)
    hw, hh = 3.2 * k, 3.9 * k  # play: half-width along x, half-height
    t = [(gx - hw * .9, cy - hh), (gx + hw * 1.1, cy), (gx - hw * .9, cy + hh)]
    tri = f'M{t[0][0]:.2f} {t[0][1]:.2f}L{t[1][0]:.2f} {t[1][1]:.2f}L{t[2][0]:.2f} {t[2][1]:.2f}Z'
    out = (f'<path d="M{a[0]:.2f} {a[1]:.2f} {b[0]:.2f} {b[1]:.2f} {c[0]:.2f} {c[1]:.2f}Z" fill="#fff" fill-opacity=".10"/>'
           f'<path d="M{a[0]:.2f} {a[1]:.2f} {b[0]:.2f} {b[1]:.2f} {c[0]:.2f} {c[1]:.2f}Z" fill="none" stroke="#fff" '
           f'stroke-opacity=".55" stroke-width="{w:.2f}" stroke-linejoin="round"/>')
    if spokes:  # each peer links to the play's matching corner
        out += "".join(f'<path d="M{u[0]:.2f} {u[1]:.2f}L{v[0]:.2f} {v[1]:.2f}" stroke="#fff" stroke-opacity=".35" stroke-width="{w * .7:.2f}"/>'
                       for u, v in ((a, t[0]), (b, t[1]), (c, t[2])))
    out += (f'<circle cx="{gx + .4:.2f}" cy="{cy:.2f}" r="{hh * 1.75:.2f}" fill="url(#hub)"/>'
            + (_relief_play(t, k) if relief else
               f'<path d="{tri}" fill="#22D3EE" stroke="#22D3EE" stroke-width="{1.6 * k:.2f}" stroke-linejoin="round"/>'))
    out += "".join(f'<circle cx="{x:.2f}" cy="{y:.2f}" r="{node * scale:.2f}" fill="url(#nd)"/>' for x, y in (a, b, c))
    return out


def _relief_play(t, k):
    """A raised play button (bevel): soft drop shadow, bright cyan body lit from the top,
    a light top edge, a dark lower edge and a glossy sheen on the upper half."""
    def path(pts, dx=0.0, dy=0.0):
        return "M" + "L".join(f"{x + dx:.2f} {y + dy:.2f}" for x, y in pts) + "Z"
    sw = 1.8 * k
    top, tip, bot = t
    return (f'<path d="{path(t, .15 * k, 1.5 * k)}" fill="#020617" fill-opacity=".5" stroke="#020617" stroke-opacity=".5" '
            f'stroke-width="{sw + 1:.2f}" stroke-linejoin="round"/>'
            f'<path d="{path(t)}" fill="url(#pb)" stroke="url(#pb)" stroke-width="{sw:.2f}" stroke-linejoin="round"/>'
            # sheen on the upper half
            f'<path d="{path(t)}" fill="url(#pg)"/>'
            # bevel: dark lower edge, light upper + left edge
            f'<path d="M{tip[0] - .3 * k:.2f} {tip[1] + .35 * k:.2f}L{bot[0] + .2 * k:.2f} {bot[1] - .1 * k:.2f}" stroke="#0E7490" '
            f'stroke-width="{.9 * k:.2f}" stroke-linecap="round"/>'
            f'<path d="M{bot[0] + .1 * k:.2f} {bot[1] - 1 * k:.2f}L{top[0] + .1 * k:.2f} {top[1] + .2 * k:.2f}L{tip[0] - 1 * k:.2f} {tip[1] - .3 * k:.2f}" '
            f'fill="none" stroke="url(#pr)" stroke-width="{.8 * k:.2f}" stroke-linecap="round" stroke-linejoin="round"/>')


RELIEF_DEFS = (lin("pb", [(0, "#A5F3FC", 1), (.55, "#22D3EE", 1), (1, "#0891B2", 1)], 0, 0, 0, 1)
               + lin("pr", [(0, "#FFFFFF", .95), (1, "#FFFFFF", .25)], 0, 0, 1, 1)
               + lin("pg", [(0, "#FFFFFF", .55), (.48, "#FFFFFF", .1), (.5, "#FFFFFF", 0), (1, "#FFFFFF", 0)], 0, 0, 0, 1))


def _orbit_tile():
    d = (lin("bg", [(0, "#151A33", 1), (1, "#07080F", 1)]) + lin("ring", RING_GRAD)
         + lin("nd", [(0, "#FFFFFF", 1), (1, "#C4B5FD", 1)]) + rad("gw", .5, .5, .5, "#8B5CF6", .45)
         + rad("hub", .5, .5, .5, "#22D3EE", .45) + RELIEF_DEFS + GLASS_DEF)
    body = (SQ.format(id="bg") + '<circle cx="32" cy="32" r="26" fill="url(#gw)"/>'
            '<circle cx="32" cy="32" r="20.5" fill="none" stroke="#fff" stroke-opacity=".08" stroke-width="4.5"/>'
            '<circle cx="32" cy="32" r="20.5" fill="none" stroke="url(#ring)" stroke-width="4.5" stroke-linecap="round" '
            'stroke-dasharray="14.5 4.6 14.5 4.6 14.5 4.6 14.5 4.6 14.5 4.6 0 200" transform="rotate(-90 32 32)"/>')
    return d, body


def orbit_mesh_play():
    d, body = _orbit_tile()
    return d, body + mesh_play_center(.62, 33, 32, 5, k=1.0) + GLASS


def orbit_mesh_play_spokes():
    d, body = _orbit_tile()
    return d, body + mesh_play_center(.62, 33, 32, 5, k=1.0, spokes=True) + GLASS


def orbit_mesh_play_big():
    d, body = _orbit_tile()
    return d, body + mesh_play_center(.7, 33, 32, 4.6, k=1.3) + GLASS


MESH_PLAY = [
    ("orbitmesh", "Orbit Mesh (now)", "Cyan dot in the middle.", orbit_mesh),
    ("orbitplay", "Orbit Mesh · play hub", "The middle hub is a cyan play button; no inner spokes.", orbit_mesh_play),
    ("orbitplayspokes", "Orbit Mesh · play hub + links", "Each peer links to a corner of the play button.", orbit_mesh_play_spokes),
    ("orbitplaybig", "Orbit Mesh · big play", "Bigger mesh and play button; reads better small.", orbit_mesh_play_big),
]


def orbit_mesh_play_3d():
    d, body = _orbit_tile()
    return d, body + mesh_play_center(.68, 33, 32, 4.5, k=1.25, relief=True) + GLASS


PLAY_3D = [
    ("orbitplay", "N Play hub (now)", "Flat cyan play.", orbit_mesh_play),
    ("orbitplay3d", "N Play hub · raised", "Raised play: shadow, top-left light, rim light, gloss.", orbit_mesh_play_3d),
]


GLASS_PLAY_DEFS = (lin("gb", [(0, "#ECFEFF", .55), (.5, "#67E8F9", .35), (1, "#22D3EE", .6)], 0, 0, .3, 1)
                   + lin("grim", [(0, "#FFFFFF", 1), (.5, "#FFFFFF", .45), (1, "#67E8F9", 1)], 0, 0, .2, 1)
                   + lin("gsh", [(0, "#FFFFFF", .8), (1, "#FFFFFF", .05)], 0, 0, 0, 1)
                   + rad("gcore", .4, .5, .65, "#22D3EE", .95))


def glass_play_mesh(scale=.68, cx=33, cy=32, node=3.2):
    """The play button IS the mesh: its corners are the three peers. Raised, frosted glass."""
    def p(x, y):
        return cx + (x - 32) * scale, cy + (y - 32) * scale
    a, b, c = p(24, 20), p(44, 32), p(24, 44)

    def path(pts, dx=0.0, dy=0.0):
        return "M" + "L".join(f"{x + dx:.2f} {y + dy:.2f}" for x, y in pts) + "Z"
    t = (a, b, c)

    def lerp(u, v, f):
        return u[0] + (v[0] - u[0]) * f, u[1] + (v[1] - u[1]) * f
    # sheen: the upper part of the glass, a clean wedge from the top corner
    sheen = (lerp(a, c, .06), lerp(a, b, .06), lerp(a, b, .72), lerp(a, c, .5))
    gx = (a[0] * 2 + b[0]) / 3
    return (f'<circle cx="{gx:.2f}" cy="{cy}" r="{15 * scale / .68:.2f}" fill="url(#hub)"/>'
            f'<path d="{path(t, .2, 1.8)}" fill="#020617" fill-opacity=".5" stroke="#020617" stroke-opacity=".5" stroke-width="4" stroke-linejoin="round"/>'
            f'<path d="{path(t)}" fill="url(#gcore)" stroke="url(#gcore)" stroke-width="3.4" stroke-linejoin="round"/>'
            f'<path d="{path(t)}" fill="url(#gb)" stroke="url(#gb)" stroke-width="3.4" stroke-linejoin="round"/>'
            f'<path d="{path(sheen)}" fill="url(#gsh)" stroke="url(#gsh)" stroke-width="1.2" stroke-linejoin="round"/>'
            f'<path d="{path(t)}" fill="none" stroke="url(#grim)" stroke-width="1.3" stroke-linejoin="round"/>'
            + "".join(f'<circle cx="{x:.2f}" cy="{y:.2f}" r="{node + .9:.2f}" fill="#22D3EE" fill-opacity=".25"/>'
                      f'<circle cx="{x:.2f}" cy="{y:.2f}" r="{node:.2f}" fill="url(#nd)"/>'
                      f'<circle cx="{x - node * .3:.2f}" cy="{y - node * .35:.2f}" r="{node * .32:.2f}" fill="#fff"/>'
                      for x, y in t))


def orbit_glass_play():
    d, body = _orbit_tile()
    return d + GLASS_PLAY_DEFS, body + glass_play_mesh() + GLASS


def orbit_glass_play_big():
    d, body = _orbit_tile()
    return d + GLASS_PLAY_DEFS, body + glass_play_mesh(.8, 33.6, 32, 3.4) + GLASS


GLASS_PLAY = [
    ("orbitplay3d", "N+ raised (now)", "Gel play inside the mesh.", orbit_mesh_play_3d),
    ("orbitglass", "Glass play = mesh", "Play fills the mesh; corners are the peers; frosted glass.", orbit_glass_play),
    ("orbitglassbig", "Glass play = mesh · big", "Same, bigger.", orbit_glass_play_big),
]


# Colour options for the glass play: (light, mid, deep, glow)
PLAY_COLORS = {
    "cyan": ("#ECFEFF", "#67E8F9", "#22D3EE", "#22D3EE"),
    "violet": ("#F5F3FF", "#C4B5FD", "#8B5CF6", "#A78BFA"),
    "pink": ("#FDF2F8", "#F9A8D4", "#EC4899", "#F472B6"),
    "white": ("#FFFFFF", "#E0E7FF", "#A5B4FC", "#C7D2FE"),
    "mint": ("#ECFDF5", "#6EE7B7", "#10B981", "#34D399"),
    "aurora": None,  # cyan -> violet -> pink, like the ring
}


def glass_defs(color):
    if color == "aurora":
        gb = lin("gb", [(0, "#ECFEFF", .55), (.45, "#A78BFA", .4), (1, "#F472B6", .6)], 0, 0, .6, 1)
        rim = lin("grim", [(0, "#FFFFFF", 1), (.5, "#FFFFFF", .45), (1, "#F9A8D4", 1)], 0, 0, .2, 1)
        core = rad("gcore", .4, .5, .65, "#8B5CF6", .95)
        hub = rad("hub", .5, .5, .5, "#8B5CF6", .45)
    else:
        light, mid, deep, glow = PLAY_COLORS[color]
        gb = lin("gb", [(0, light, .55), (.5, mid, .35), (1, deep, .6)], 0, 0, .3, 1)
        rim = lin("grim", [(0, "#FFFFFF", 1), (.5, "#FFFFFF", .45), (1, mid, 1)], 0, 0, .2, 1)
        core = rad("gcore", .4, .5, .65, deep, .95)
        hub = rad("hub", .5, .5, .5, glow, .45)
    return gb + rim + lin("gsh", [(0, "#FFFFFF", .8), (1, "#FFFFFF", .05)], 0, 0, 0, 1) + core, hub


def orbit_glass_color(color):
    def fn():
        d, body = _orbit_tile()
        defs, hub = glass_defs(color)
        d = d.replace(rad("hub", .5, .5, .5, "#22D3EE", .45), hub)
        glow = "#22D3EE" if color == "aurora" else PLAY_COLORS[color][3]
        g = glass_play_mesh(.8, 33.6, 32, 3.4).replace('fill="#22D3EE" fill-opacity=".25"', f'fill="{glow}" fill-opacity=".25"')
        return d + defs, body + g + GLASS
    return fn


PLAY_COLOR_SET = [("glass_" + c, c.capitalize(), "", orbit_glass_color(c)) for c in PLAY_COLORS]
