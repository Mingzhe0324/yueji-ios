"""Draw the MoneyTrack app icons: a budget ring around three rising bars.

Needs Pillow and NumPy. Run from the repo root:
    python scripts/generate_icon.py
Writes, each in Apple's three home-screen appearances (default, dark and tinted; opaque RGB, 1024 px):

    AppIcon         white on blue, the app's own icon
    AppIconHello    the ring in the colours of the categories, on white
    AppIconNight    a glowing ring on black
    AppIconClassic  white on green

the first three also in layers (YueJi/Icons/*.icon, Apple's Icon Composer format) for iOS 26 and later, the identical
in-app picture YueJiLogo, the small pictures of the other icons, and the YueJiIcon@2x/@3x fallbacks that AltStore shows.
The icon sets keep their names from before 3.0.0, so an icon somebody chose turns into its successor by itself.
"""
from pathlib import Path
import json
import math

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / "YueJi/Assets.xcassets"
SIDE, FINE = 1024, 2
RADIUS, STROKE, SHARE = 292.0, 92.0, 0.74
WHITE = (255, 255, 255)
MINT, BLUE = (52, 224, 161), (47, 139, 255)
PARTS = [(47, 139, 255), (23, 191, 189), (255, 149, 0), (201, 62, 222)]


def grid():
    n = SIDE * FINE
    y, x = np.mgrid[0:n, 0:n].astype(np.float32)
    return (x + 0.5) / FINE - SIDE / 2, (y + 0.5) / FINE - SIDE / 2


X, Y = grid()
AROUND = (np.arctan2(X, -Y) / (2 * math.pi)) % 1.0  # 0 at the top, clockwise
OUT = np.hypot(X, Y)


def soft(distance):
    return np.clip(0.5 - distance * FINE, 0, 1)


def cap(at, reach):
    return np.hypot(X - RADIUS * math.sin(2 * math.pi * at), Y + RADIUS * math.cos(2 * math.pi * at)) - reach


def arc(start, end):
    """The ring from one part of the way round to another, with round ends."""
    band = np.abs(OUT - RADIUS) - STROKE / 2
    inside = (AROUND >= start) & (AROUND <= end)
    return soft(np.minimum(np.where(inside, band, 1e6), np.minimum(cap(start, STROKE / 2), cap(end, STROKE / 2))))


def bars():
    shape = np.full_like(X, 1e6)
    for index, high in enumerate((112, 172, 236)):
        cx, cy, wide, corner = (index - 1) * 98.0, 118 - high / 2, 32.0, 20.0
        dx, dy = np.abs(X - cx) - wide + corner, np.abs(Y - cy) - high / 2 + corner
        shape = np.minimum(shape, np.hypot(np.maximum(dx, 0), np.maximum(dy, 0)) + np.minimum(np.maximum(dx, dy), 0) - corner)
    return soft(shape)


def ink(colour):
    return np.broadcast_to(np.array(colour, np.float32), X.shape + (3,))


def turning(first, last):
    part = np.clip(AROUND / SHARE, 0, 1)
    part = np.where(AROUND > (1 + SHARE) / 2, 0, part)[..., None]
    return np.array(first, np.float32) * (1 - part) + np.array(last, np.float32) * part


TRACK, RING, BARS = soft(np.abs(OUT - RADIUS) - STROKE / 2), arc(0, SHARE), bars()


def drawing(name, mode):
    """Its background from top to bottom, and its layers: name, colour, how much of it is there."""
    if mode == "tinted":
        return ((34, 34, 34), (6, 6, 6)), [("track", ink(WHITE), TRACK * 0.26), ("ring", ink(WHITE), RING), ("bars", ink(WHITE), BARS)]
    dark = mode == "dark"
    if name == "AppIconHello":
        layers, start = [], 0.035
        for index, colour in enumerate(PARTS):
            wide = (0.30, 0.20, 0.14, 0.076)[index]
            layers.append((f"part{index + 1}", ink(colour), arc(start, start + wide)))
            start += wide + 0.071
        return ((30, 33, 42), (10, 11, 15)) if dark else ((255, 255, 255), (233, 239, 250)), layers + [("bars", ink((47, 139, 255)), BARS)]
    if name == "AppIconNight":
        return ((30, 33, 42), (8, 9, 13)), [("track", ink(WHITE), TRACK * 0.12), ("ring", turning(MINT, BLUE), RING), ("bars", ink(WHITE), BARS)]
    day, night = (((46, 208, 140), (0, 146, 96)), ((10, 84, 62), (4, 34, 26))) if name == "AppIconClassic" else (((74, 160, 255), (0, 84, 226)), ((22, 62, 140), (7, 20, 58)))
    return night if dark else day, [("track", ink(WHITE), TRACK * 0.26), ("ring", ink(WHITE), RING), ("bars", ink(WHITE), BARS)]


def small(picture, mode):
    return Image.fromarray(np.clip(picture + 0.5, 0, 255).astype(np.uint8), mode).resize((SIDE, SIDE), Image.BOX)


def flat(name, mode):
    (top, bottom), layers = drawing(name, mode)
    down = ((Y + SIDE / 2) / SIDE)[..., None]
    page = np.array(top, np.float32) * (1 - down) + np.array(bottom, np.float32) * down
    for _, colour, cover in layers:
        page = page * (1 - cover[..., None]) + colour * cover[..., None]
    return small(page, "RGB")


def slope(colours):
    names = ["srgb:" + ",".join(f"{part / 255:.5f}" for part in colour) + ",1.00000" for colour in colours]
    return {"linear-gradient": names, "orientation": {"start": {"x": 0.5, "y": 0}, "stop": {"x": 0.5, "y": 1}}}


def bundle(name):
    folder = ROOT / f"YueJi/Icons/{name}.icon"
    (folder / "Assets").mkdir(parents=True, exist_ok=True)
    day, layers = drawing(name, "default")
    for layer, colour, cover in layers:
        small(np.dstack([colour, cover * 255]), "RGBA").save(folder / f"Assets/{layer}.png", optimize=True)
    for old in (folder / "Assets").iterdir():
        if old.stem not in {layer for layer, _, _ in layers}: old.unlink()

    def group(title, names, glass):
        return {"name": title, "layers": [{"glass": glass, "image-name": f"{one}.png", "name": one} for one in names],
                "shadow": {"kind": "neutral" if glass else "none", "opacity": 0.35 if glass else 0.5}, "specular": glass,
                "translucency": {"enabled": False, "value": 0.5}}
    rings = [layer for layer, _, _ in layers if layer.startswith(("ring", "part"))]
    groups = [group("bars", ["bars"], True), group("ring", rings, True)]
    if any(layer == "track" for layer, _, _ in layers): groups.append(group("track", ["track"], False))
    document = {"fill-specializations": [{"value": slope(day)}, {"appearance": "dark", "value": slope(drawing(name, "dark")[0])}],
                "groups": groups, "supported-platforms": {"squares": ["iOS"]}}
    (folder / "icon.json").write_text(json.dumps(document, indent=2) + "\n", newline="\n")


def main():
    for name in ("AppIcon", "AppIconHello", "AppIconNight", "AppIconClassic"):
        drawn = {mode: flat(name, mode) for mode in ("default", "dark", "tinted")}
        for mode, end in (("default", ""), ("dark", "-dark"), ("tinted", "-tinted")):
            drawn[mode].save(ASSETS / f"{name}.appiconset/Icon{end}.png", optimize=True)
        picture = "YueJiLogo" if name == "AppIcon" else name.replace("AppIcon", "Icon")
        for mode, end in (("default", ""), ("dark", "-dark")):
            image = drawn[mode] if name == "AppIcon" else drawn[mode].resize((240, 240), Image.LANCZOS)
            image.save(ASSETS / f"{picture}.imageset/{picture}{end}.png", optimize=True)
        if name == "AppIcon":
            for scale in (2, 3):
                drawn["default"].resize((60 * scale, 60 * scale), Image.LANCZOS).save(ROOT / f"YueJi/YueJiIcon@{scale}x.png", optimize=True)
        if name != "AppIconClassic": bundle(name)
        print(name)


if __name__ == "__main__":
    main()
