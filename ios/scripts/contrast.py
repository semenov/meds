#!/usr/bin/env python3
"""Generates the app palette and checks it against WCAG (>= 4.5:1 for all text).

Each color is a bright fill (Apple's system colors, a few deepened just enough for white
text). Cards use white text on the deeper fills and a deep shade of the same hue on the
light ones (orange, green, teal…). `ink` is the color for text, dots and tags on the
screen background, per theme.  Prints the Swift table for PillColor.swatches.
   scripts/contrast.py          check + print Swift
"""
WHITE, LIGHT_BG, DARK_BG = "#FFFFFF", "#FFFFFF", "#1C1C1E"
BASE = [("indigo", "#5856D6"), ("orange", "#FF9500"), ("green", "#34C759"), ("pink", "#DE274A"),
        ("teal", "#30B0C7"), ("purple", "#A44DD1"), ("yellow", "#FFCC00"), ("blue", "#0070EB"),
        ("red", "#DB3329"), ("mint", "#00C7BE")]

def rgb(h): return [int(h[i:i + 2], 16) for i in (1, 3, 5)]
def hexs(c): return "#%02X%02X%02X" % tuple(c)
def mix(h, t, to):  # t of the way towards white (255) or black (0)
    return hexs([round(c + (to - c) * t) for c in rgb(h)])
def lum(h):
    f = lambda c: c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4
    r, g, b = [f(c / 255) for c in rgb(h)]
    return 0.2126 * r + 0.7152 * g + 0.0722 * b
def cr(a, b):
    x, y = sorted([lum(a), lum(b)], reverse=True)
    return (x + 0.05) / (y + 0.05)
def until(h, to, bg, need=4.6):  # move h towards `to` until it reads on bg
    t = 0.0
    while cr(mix(h, t, to), bg) < need: t += 0.01
    return mix(h, t, to)

ok, rows = True, []
for name, fill in BASE:
    white_text = cr(fill, WHITE) >= 4.5
    if white_text:   # top = fill, bottom a bit deeper
        top, bottom, on = fill, mix(fill, 0.12, 0), WHITE
    else:            # top a bit lighter, bottom = fill; text: the hue, deep
        top, bottom = mix(fill, 0.15, 255), fill
        on = until(fill, 0, fill, 6.0)
    ink_light = until(fill, 0, LIGHT_BG)
    ink_dark = until(fill, 255, DARK_BG)
    checks = {"text/top": cr(on, top), "text/bottom": cr(on, bottom),
              "ink light": cr(ink_light, LIGHT_BG), "ink dark": cr(ink_dark, DARK_BG)}
    bad = [k for k, v in checks.items() if v < 4.5]
    ok &= not bad
    print(f"{name:7} " + "  ".join(f"{k} {v:5.2f}" for k, v in checks.items()) + ("  FAIL " + ",".join(bad) if bad else ""))
    rows.append((name, top, bottom, on, ink_light, ink_dark))

print("\n    static let swatches: [Swatch] = [")
for name, top, bottom, on, il, idk in rows:
    h = lambda x: "0x" + x[1:]
    print(f"        Swatch(top: {h(top)}, bottom: {h(bottom)}, text: {h(on)}, ink: {h(il)}, inkDark: {h(idk)}),  // {name}")
print("    ]")
raise SystemExit(0 if ok else 1)
