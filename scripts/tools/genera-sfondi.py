#!/usr/bin/env python3
"""Genera gli sfondi di Ubuntu Famiglia (assets/wallpapers/*.jpg).

Sfondi astratti stile macOS: un cielo sfumato e colline/onde morbide una davanti
all'altra, leggermente sfocate. Sono disegnati da questo script (SVG renderizzato
con librsvg tramite GdkPixbuf), quindi liberi da qualunque licenza di terzi.

Uso:  python3 scripts/tools/genera-sfondi.py [cartella]     (default: assets/wallpapers)
Serve solo python3-gi con GdkPixbuf e il loader SVG (presenti in Ubuntu Desktop).
"""
import math
import os
import sys
import tempfile

import gi

gi.require_version("GdkPixbuf", "2.0")
from gi.repository import GdkPixbuf  # noqa: E402

W, H = 3840, 2160
M = 120  # margine disegnato in più e poi tagliato: la sfocatura non lascia bordi chiari ai lati

# nome: (cielo dall'alto in basso, sole/alone (cx, cy, raggio, colore, opacità),
#        onde dal fondo verso il primo piano: (altezza media, ampiezza, lunghezze d'onda, fase, colore alto, colore basso))
SFONDI = {
    "lago": (
        ["#cfe6ff", "#e6f1ff", "#fdf3e7"],
        (0.70, 0.30, 0.20, "#fff4d6", 0.85),
        [
            (0.52, 0.060, (1.25, 0.55), 0.3, "#a9c9f2", "#8fb6ea"),
            (0.60, 0.050, (1.05, 0.40), 1.7, "#86afe6", "#6b98da"),
            (0.70, 0.045, (0.85, 0.35), 2.9, "#5f8fd6", "#4677c6"),
            (0.80, 0.040, (0.95, 0.45), 4.2, "#3f6fc0", "#2d5aa8"),
            (0.90, 0.030, (1.15, 0.50), 5.6, "#2a5199", "#1f3f7d"),
        ],
    ),
    "alba": (
        ["#ffe3d3", "#ffd9e3", "#efe0ff"],
        (0.28, 0.32, 0.22, "#fff1c9", 0.9),
        [
            (0.55, 0.055, (1.10, 0.45), 0.9, "#ffc9c2", "#ffb3b8"),
            (0.64, 0.050, (0.95, 0.40), 2.1, "#f7a5bb", "#ee8fb0"),
            (0.73, 0.045, (0.80, 0.35), 3.3, "#d88bc4", "#c477bd"),
            (0.82, 0.040, (1.00, 0.45), 4.6, "#a876c6", "#9064b8"),
            (0.91, 0.030, (1.20, 0.55), 5.9, "#7a5cb0", "#664c9c"),
        ],
    ),
    "prato": (
        ["#d8efff", "#eef8f0", "#fbf8e6"],
        (0.62, 0.26, 0.20, "#fffbe0", 0.9),
        [
            (0.54, 0.055, (1.20, 0.50), 0.5, "#bfe3c8", "#a9d8b6"),
            (0.63, 0.050, (1.00, 0.42), 1.9, "#93cfa2", "#7cc28f"),
            (0.72, 0.045, (0.85, 0.36), 3.1, "#64b37c", "#4f9f69"),
            (0.81, 0.040, (1.00, 0.45), 4.4, "#3f915a", "#327c4b"),
            (0.90, 0.030, (1.15, 0.52), 5.7, "#2c6e45", "#225a38"),
        ],
    ),
    "notte": (
        ["#0b1230", "#18204a", "#2a2560"],
        (0.72, 0.24, 0.16, "#c9d6ff", 0.35),
        [
            (0.54, 0.055, (1.20, 0.50), 0.4, "#28306b", "#222a5f"),
            (0.63, 0.050, (1.00, 0.42), 1.8, "#232a63", "#1d2457"),
            (0.72, 0.045, (0.85, 0.36), 3.0, "#1d2358", "#171d4b"),
            (0.81, 0.040, (1.00, 0.45), 4.3, "#161b48", "#11163c"),
            (0.90, 0.030, (1.15, 0.52), 5.6, "#0f1336", "#0b0f2b"),
        ],
    ),
}


def wave_path(mid, amp, lengths, phase):
    """Contorno di un'onda (somma di due sinusoidi) chiuso verso il basso."""
    pts = []
    steps = 96
    for i in range(steps + 1):
        x = W * i / steps
        t = x / W
        y = mid * H + amp * H * (
            math.sin(2 * math.pi * t / lengths[0] + phase)
            + 0.45 * math.sin(2 * math.pi * t / lengths[1] + phase * 1.7)
        ) / 1.45
        pts.append((x, y))
    d = [f"M -200 {pts[0][1]:.1f} L 0 {pts[0][1]:.1f}"]
    # curva liscia: Catmull-Rom -> Bézier
    for i in range(len(pts) - 1):
        p0 = pts[max(i - 1, 0)]
        p1, p2 = pts[i], pts[i + 1]
        p3 = pts[min(i + 2, len(pts) - 1)]
        c1 = (p1[0] + (p2[0] - p0[0]) / 6, p1[1] + (p2[1] - p0[1]) / 6)
        c2 = (p2[0] - (p3[0] - p1[0]) / 6, p2[1] - (p3[1] - p1[1]) / 6)
        d.append(f"C {c1[0]:.1f} {c1[1]:.1f} {c2[0]:.1f} {c2[1]:.1f} {p2[0]:.1f} {p2[1]:.1f}")
    d.append(f"L {W + 200} {pts[-1][1]:.1f} L {W + 200} {H + 200} L -200 {H + 200} Z")
    return " ".join(d)


def svg_for(sky, sun, waves):
    stops = "".join(
        f'<stop offset="{i / (len(sky) - 1):.2f}" stop-color="{c}"/>' for i, c in enumerate(sky)
    )
    cx, cy, r, sc, so = sun
    parts = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{W + 2 * M}" height="{H + 2 * M}" '
        f'viewBox="{-M} {-M} {W + 2 * M} {H + 2 * M}">',
        "<defs>",
        f'<linearGradient id="sky" x1="0" y1="0" x2="0" y2="1">{stops}</linearGradient>',
        f'<radialGradient id="sun"><stop offset="0" stop-color="{sc}" stop-opacity="{so}"/>'
        f'<stop offset="1" stop-color="{sc}" stop-opacity="0"/></radialGradient>',
        '<filter id="soft" x="-10%" y="-10%" width="120%" height="120%"><feGaussianBlur stdDeviation="6"/></filter>',
    ]
    for i, (_, _, _, _, top, bottom) in enumerate(waves):
        parts.append(
            f'<linearGradient id="w{i}" x1="0" y1="0" x2="0" y2="1">'
            f'<stop offset="0" stop-color="{top}"/><stop offset="1" stop-color="{bottom}"/></linearGradient>'
        )
    parts.append("</defs>")
    parts.append(f'<rect x="{-M}" y="{-M}" width="{W + 2 * M}" height="{H + 2 * M}" fill="url(#sky)"/>')
    parts.append(f'<circle cx="{cx * W:.0f}" cy="{cy * H:.0f}" r="{r * W:.0f}" fill="url(#sun)"/>')
    for i, (mid, amp, lengths, phase, _, _) in enumerate(waves):
        # le onde lontane più sfocate (prospettiva aerea), quelle vicine nitide
        filt = ' filter="url(#soft)"' if i < 2 else ""
        parts.append(f'<path d="{wave_path(mid, amp, lengths, phase)}" fill="url(#w{i})"{filt}/>')
    parts.append("</svg>")
    return "\n".join(parts)


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(here, "..", "..", "assets", "wallpapers")
    os.makedirs(out, exist_ok=True)
    for name, (sky, sun, waves) in SFONDI.items():
        with tempfile.NamedTemporaryFile("w", suffix=".svg", delete=False) as f:
            f.write(svg_for(sky, sun, waves))
            tmp = f.name
        try:
            pb = GdkPixbuf.Pixbuf.new_from_file_at_size(tmp, W + 2 * M, H + 2 * M).new_subpixbuf(M, M, W, H)
            if pb.get_has_alpha():  # JPEG senza canale alfa
                flat = GdkPixbuf.Pixbuf.new(GdkPixbuf.Colorspace.RGB, False, 8, W, H)
                pb.composite(flat, 0, 0, W, H, 0, 0, 1, 1, GdkPixbuf.InterpType.BILINEAR, 255)
                pb = flat
            dest = os.path.join(out, f"{name}.jpg")
            pb.savev(dest, "jpeg", ["quality"], ["90"])
            print(f"{dest} ({os.path.getsize(dest) // 1024} KB)")
        finally:
            os.unlink(tmp)


if __name__ == "__main__":
    main()
