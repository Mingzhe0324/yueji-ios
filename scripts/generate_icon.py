"""Draw the YueJi app icons.

The smiling moon that lives in the app, with its gold star, on the app's blue sky. Needs Pillow and NumPy. Run from the
repo root:
    python scripts/generate_icon.py
Writes, each in Apple's three home-screen appearances (default, dark and tinted; opaque RGB, 1024 px, from which Xcode
derives every smaller size):

    AppIcon        the whole moon
    AppIconHello   the moon close up, laughing
    AppIconNight   the whole moon, always at night

the same three in layers (YueJi/Icons/*.icon, Apple's Icon Composer format), which iOS 26 and later draw as glass and
turn see-through or into one colour with the person's Home Screen, and what is made from the flat ones: the identical
in-app picture YueJiLogo, the small pictures the app shows of the other icons,
and the YueJiIcon@2x/@3x fallbacks (the icon AltStore shows, read from CFBundleIconFiles). AppIconClassic, the icon
before 2.1.0 (a glass moon with three entries), is kept as it was and isn't drawn here; only its small picture is.

Every icon is a full square that the system masks: no corners and no outer shadow baked in. The moon's body is the app's
own artwork (MoonFriend/large); its face and its star are drawn here from the same curves as in MoonDrawing.swift and
MoonStar, the face larger than in the app, because an icon is often no more than a few millimetres wide.
"""
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path
import json
import math
import re
import shutil

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / "YueJi/Assets.xcassets"
SIZE = 1024
FINE = 2  # drawn this many times larger, then averaged: smooth edges

INK = (13, 22, 80)
BLUSH = (253, 154, 114)
TONGUE = (255, 127, 107)
WHITE = (255, 255, 255)
DAY = [(0, (70, 184, 255)), (0.5, (18, 140, 255)), (1, (0, 98, 232))]  # the app's blue, lighter at the top
NIGHT = [(0, (20, 34, 104)), (0.55, (8, 20, 78)), (1, (3, 9, 44))]
BLACK = [(0, (0, 0, 0)), (1, (0, 0, 0))]
GOLD = [(0, (255, 250, 196)), (0.45, (255, 232, 107)), (1, (255, 190, 50))]

# Where the moon stands on the 1024 px square: its width, its middle, and how much larger its face and star are.
WHOLE = dict(width=862, cx=520, cy=508, face=1.36, star=1.62)
CLOSE = dict(width=1160, cx=536, cy=470, face=1.20, star=1.30, mouth=1.0, wide=1.05)
# The far stars of the night: x, y, radius, brightness.
FAR = ((128, 150, 19, 0.9), (770, 116, 12, 0.6), (902, 236, 15, 0.75), (116, 866, 14, 0.7), (902, 842, 19, 0.9),
       (640, 66, 9, 0.45), (960, 610, 9, 0.5))
FAR_CLOSE = ((640, 120, 13, 0.7), (930, 306, 11, 0.6), (716, 420, 9, 0.5))


def curve(path):
    """Points along an SVG path made of M and C commands."""
    points, here = [], None
    for command, text in re.findall(r"([MC])([^MCZ]*)", path):
        v = [float(x) for x in re.findall(r"-?\d+\.?\d*", text)]
        if command == "M":
            here = (v[0], v[1])
            points.append(here)
            continue
        for i in range(0, len(v), 6):
            a, b, c, d = here, (v[i], v[i + 1]), (v[i + 2], v[i + 3]), (v[i + 4], v[i + 5])
            for step in range(1, 25):
                t = step / 24
                u = 1 - t
                points.append(tuple(u**3 * a[k] + 3 * u * u * t * b[k] + 3 * u * t * t * c[k] + t**3 * d[k] for k in (0, 1)))
            here = d
    return points


def oval(rx, ry):
    return [(rx * math.cos(i * math.pi / 48), ry * math.sin(i * math.pi / 48)) for i in range(96)]


def mouth(opened, wide):
    """A smile, from closed (0) to laughing (1); the same curve as MoonFace draws."""
    w, ends = 28 * wide, -9.5 * (1 - 0.15 * opened)
    low, up = 9.5 * (1 - opened) + 26 * opened, 9.5 * (1 - opened) - 5 * opened
    top, base = ends + (up - ends) * 0.9, ends + (low - ends) * 0.8
    return curve(f"M{-w:.3f} {ends:.3f}"
                 f"C{-w * .86:.3f} {top:.3f} {-w * .42:.3f} {up:.3f} 0 {up:.3f} {w * .42:.3f} {up:.3f} {w * .86:.3f} {top:.3f} {w:.3f} {ends:.3f}"
                 f"C{w * .92:.3f} {base:.3f} {w * .5:.3f} {low:.3f} 0 {low:.3f} {-w * .5:.3f} {low:.3f} {-w * .92:.3f} {base:.3f} {-w:.3f} {ends:.3f}Z")


STAR = curve("M50 3C53 3 54.6 5.4 55.6 9C60 30 66 42.5 94 51.6C98 53 100 54.4 100 56.4C100 58.6 98 60 94 61.2C68 68.6 60 82 "
             "55.4 103C54.4 107.4 53 110 50 110C47 110 45.6 107.4 44.6 103C40 82 32 68.6 6 61.2C2 60 0 58.6 0 56.4C0 54.4 2 "
             "53 6 51.6C34 42.5 40 30 44.4 9C45.4 5.4 47 3 50 3Z")


def ramp(stops, t):
    """The colour at t (0–1), an array, between stops."""
    places = [stop[0] for stop in stops]
    return np.stack([np.interp(t, places, [stop[1][k] for stop in stops]) for k in range(3)], -1).astype(np.float32)


def blurred(plane, radius):
    """A Gaussian blur that keeps fractions, so that slow gradients stay smooth."""
    reach = int(radius * 3)
    weights = np.exp(-np.arange(-reach, reach + 1) ** 2 / (2 * radius**2))
    weights /= weights.sum()
    for axis in (0, 1):
        plane = np.apply_along_axis(np.convolve, axis, plane, weights, "same")
    return plane.astype(np.float32)


class Picture:
    """A square painted back to front, in units of 1/1024 of its side. Masks are arrays of 0–1."""

    def __init__(self, sky, light, at, spread, strength):
        self.side = SIZE * FINE
        self.y, self.x = (np.mgrid[0:self.side, 0:self.side].astype(np.float32) + 0.5) / FINE
        self.rgb = ramp(sky, self.y / SIZE)
        self.paint(light, self.glow(*at, spread) * strength)

    def glow(self, x, y, spread):
        return np.exp(-((self.x - x) ** 2 + (self.y - y) ** 2) / (2 * spread**2))

    def paint(self, color, mask):
        mask = np.clip(mask, 0, 1)[..., None]
        self.rgb = self.rgb * (1 - mask) + np.asarray(color, np.float32) * mask

    def shape(self, points, stroke=0.0):
        """A filled outline, its edge widened by half a round stroke."""
        k = FINE * 2
        image = Image.new("L", (SIZE * k, SIZE * k))
        pen = ImageDraw.Draw(image)
        points = [(x * k, y * k) for x, y in points]
        pen.polygon(points, fill=255)
        if stroke:
            r = stroke * k / 2
            pen.line(points + points[:2], fill=255, width=max(1, round(2 * r)), joint="curve")
            for x, y in points:
                pen.ellipse((x - r, y - r, x + r, y + r), fill=255)
        return np.asarray(image.resize((self.side, self.side), Image.BOX), np.float32) / 255

    def soft(self, mask, radius):
        image = Image.fromarray(np.clip(mask * 255 + 0.5, 0, 255).astype(np.uint8))
        return np.asarray(image.filter(ImageFilter.GaussianBlur(radius * FINE)), np.float32) / 255

    def lowered(self, mask, dx, dy):
        """A mask moved right and down; what leaves the picture is gone."""
        dx, dy = dx * FINE, dy * FINE
        moved = np.zeros_like(mask)
        moved[dy:, dx:] = mask[:self.side - dy, :self.side - dx]
        return moved

    def image(self):
        flat = self.rgb.reshape(SIZE, FINE, SIZE, FINE, 3).mean((1, 3))
        return Image.fromarray(np.clip(flat + 0.5, 0, 255).astype(np.uint8))


class Moon:
    """The moon at its place in a picture. Its own units are those of its artwork, 732 by 730."""

    def __init__(self, picture, width, cx, cy, face, star, mouth=0.0, wide=1.0):
        self.picture, self.k, self.cx, self.cy = picture, width / 720, cx, cy
        self.face_size, self.star_size, self.mouth, self.wide = face, star, mouth, wide

    def at(self, x, y):
        return self.cx + (x - 366) * self.k, self.cy + (y - 365) * self.k

    def body(self):
        """Its colours and its outline."""
        art = Image.open(ASSETS / "MoonFriend/large.imageset/large.png").convert("RGBA")
        art = np.asarray(art, np.float32)
        alpha = art[..., 3:] / 255
        # The artwork carries a fine grain that nobody sees and that would triple the file. Its light stays.
        lit = np.concatenate([art[..., :3] * alpha, alpha * 255], -1)
        solid = Image.fromarray(lit[..., 3].astype(np.uint8)).filter(ImageFilter.MinFilter(9))
        inside = np.clip((np.asarray(solid, np.float32) - 250) / 5, 0, 1)
        step = 1 / (self.k * FINE)
        place = (step, 0, 366 - self.cx / self.k, 0, step, 365 - self.cy / self.k)
        planes = []
        for i in range(4):
            channel = Image.fromarray(lit[..., i] * (1 - inside) + blurred(lit[..., i], 2.2) * inside)
            planes.append(np.asarray(channel.transform((self.picture.side,) * 2, Image.AFFINE, place, Image.BICUBIC), np.float32))
        cover = np.clip(planes[3] / 255, 0, 1)
        return np.clip(np.stack(planes[:3], -1) / np.maximum(cover, 1e-3)[..., None], 0, 255), cover

    def draw_face(self):
        c, s = math.cos(math.radians(17)), math.sin(math.radians(17))
        size, picture = self.face_size, self.picture

        def placed(points, x, y):
            spots = [((a + x) * size, (b + y) * size) for a, b in points]
            return [self.at(339 + u * c - v * s, 483 + u * s + v * c) for u, v in spots]

        for x, y in ((-135, 28), (135, 24)):
            picture.paint(BLUSH, picture.soft(picture.shape(placed(oval(36, 30), x, y)), 3 * self.k * size) * 0.85)
        for x in (-81, 81):
            picture.paint(INK, picture.shape(placed(oval(19, 26.5), x, -16), 8 * size * self.k))
            picture.paint(WHITE, picture.shape(placed(oval(7.6, 7.6), x + 3, -27)))
        lips = placed(mouth(self.mouth, self.wide), 0, 27)
        picture.paint(INK, picture.shape(lips, (14 - 3 * self.mouth) * size * self.k))
        if self.mouth > 0.3:
            tongue = picture.shape(placed(oval(19, 13), 0, 40 + 14 * self.mouth))
            picture.paint(TONGUE, tongue * picture.shape(lips))

    def star_points(self):
        size = self.star_size
        return [self.at(515 + (a - 50) * size, 214 + (b - 56.5) * size) for a, b in STAR]

    def draw_star(self, glow):
        size, picture, points = self.star_size, self.picture, self.star_points()
        mask = picture.shape(points, 2.4 * size * self.k)
        picture.paint((255, 214, 92), picture.soft(mask, 26) * glow)
        picture.paint((255, 214, 92), picture.soft(mask, 9) * glow * 0.6)
        top, low = min(p[1] for p in points), max(p[1] for p in points)
        picture.paint(ramp(GOLD, (picture.y - top) / (low - top)), mask)
        x, y = self.at(515 - 5 * size, 214 - 9 * size)
        picture.paint((255, 255, 246), mask * picture.glow(x, y, 17 * size * self.k) * 0.85)


def far_star(picture, x, y, radius, brightness):
    mask = picture.shape([(x + (a - 50) / 50 * radius, y + (b - 56.5) / 50 * radius) for a, b in STAR], 0.6)
    picture.paint(WHITE, picture.soft(mask, radius * 0.5) * brightness * 0.5)
    picture.paint(WHITE, mask * brightness)


def icon(job):
    """One icon in one appearance: default, dark or tinted."""
    pose, far, mode = job
    if mode == "default":
        picture = Picture(DAY, (150, 222, 255), (470, 330), 330, 0.62)
    elif mode == "dark":
        picture = Picture(NIGHT, (24, 62, 214), (512, 512), 300, 0.74)
        for star in far:
            far_star(picture, *star)
    else:
        picture = Picture(BLACK, (0, 0, 0), (0, 0), 1, 0)
    moon = Moon(picture, **pose)
    colors, cover = moon.body()
    if mode == "default":
        picture.paint((0, 46, 150), picture.soft(picture.lowered(cover, 3, 20), 22) * 0.42)
    elif mode == "dark":
        picture.paint((52, 96, 255), picture.soft(cover, 34) * 0.75)
        picture.paint((255, 214, 110), picture.soft(cover, 8) * 0.55)
    picture.paint(colors, cover)
    moon.draw_face()
    moon.draw_star({"default": 0.5, "dark": 0.8, "tinted": 0}[mode])
    image = picture.image()
    # Tinted icons are grayscale: the system maps their brightness to the colour the user picked.
    return image.convert("L").convert("RGB") if mode == "tinted" else image


# MARK: In layers

def matte(draw):
    """What a drawing covers and in which colours, from the same drawing once on black and once on white."""
    flat = []
    for value in (0, 255):
        plain = (value,) * 3
        picture = Picture([(0, plain), (1, plain)], plain, (0, 0), 1, 0)
        draw(picture)
        flat.append(picture.rgb.reshape(SIZE, FINE, SIZE, FINE, 3).mean((1, 3)))
    cover = np.clip(1 - (flat[1] - flat[0]).mean(-1) / 255, 0, 1)
    color = np.clip(flat[0] / np.maximum(cover, 1e-3)[..., None], 0, 255)
    return Image.fromarray(np.dstack([color, cover * 255]).round().astype(np.uint8), "RGBA")


def layer(job):
    """One layer, alone on nothing. The body, the star and the face are glass or lie on it; day and night are the light
    behind them."""
    name, pose, far = job

    def draw(picture):
        moon = Moon(picture, **pose)
        if name == "moon":
            colors, cover = moon.body()
            picture.paint(colors, cover)
        elif name == "face":
            moon.draw_face()
        elif name == "star":
            moon.draw_star(0)
        elif name == "glow":
            mask = picture.shape(moon.star_points(), 2.4 * moon.star_size * moon.k)
            picture.paint((255, 214, 92), picture.soft(mask, 26) * 0.6)
            picture.paint((255, 214, 92), picture.soft(mask, 9) * 0.36)
        elif name == "day":
            picture.paint((150, 222, 255), picture.glow(470, 330, 330) * 0.62)
        elif name == "night":
            picture.paint((24, 62, 214), picture.glow(512, 512, 300) * 0.74)
            for star in far:
                far_star(picture, *star)
            _, cover = moon.body()
            picture.paint((52, 96, 255), picture.soft(cover, 34) * 0.75)
            picture.paint((255, 214, 110), picture.soft(cover, 8) * 0.4)
    return matte(draw)


def slope(stops):
    """The sky, as a gradient the system draws itself."""
    def color(rgb):
        return "srgb:" + ",".join(f"{value / 255:.5f}" for value in rgb) + ",1.00000"
    return {"linear-gradient": [color(stops[0][1]), color(stops[-1][1])],
            "orientation": {"start": {"x": 0.5, "y": 0}, "stop": {"x": 0.5, "y": 1}}}


def bundle(folder, always_night):
    """The icon.json of a layered icon: what lies in front comes first."""
    def piece(name, glass=False, shown=None):
        entry = {"glass": glass, "image-name": f"{name}.png", "name": name}
        if shown:
            entry["hidden-specializations"] = [{"value": "default" not in shown}, {"appearance": "dark", "value": "dark" not in shown},
                                               {"appearance": "tinted", "value": True}]
        return entry

    def group(name, layers, shadow="none", opacity=0.5, specular=False):
        return {"name": name, "layers": layers, "shadow": {"kind": shadow, "opacity": opacity}, "specular": specular,
                "translucency": {"enabled": False, "value": 0.5}}
    night, day = slope(NIGHT), slope(DAY)
    sky = [piece("night", shown=("default", "dark"))] if always_night else [piece("night", shown=("dark",)), piece("day", shown=("default",))]
    document = {
        "fill-specializations": [{"value": night if always_night else day}, {"appearance": "dark", "value": night}],
        "groups": [
            group("star", [piece("star", glass=True)], "layer-color", 0.6, True),
            group("face", [piece("face")]),
            group("moon", [piece("moon", glass=True)], "neutral", 0.5, True),
            group("sky", [piece("glow", shown=("default", "dark")), *sky]),
        ],
        "supported-platforms": {"squares": ["iOS"]},
    }
    (folder / "icon.json").write_text(json.dumps(document, indent=2) + "\n", newline="\n")
    return {entry["image-name"][:-4] for group in document["groups"] for entry in group["layers"]}


LAYERED = {"AppIcon": (WHOLE, FAR, False), "AppIconHello": (CLOSE, FAR_CLOSE, False), "AppIconNight": (WHOLE, FAR, True)}


def write_layered(pool):
    jobs = {}
    for name, (pose, far, always_night) in LAYERED.items():
        folder = ROOT / f"YueJi/Icons/{name}.icon"
        if folder.exists():
            shutil.rmtree(folder)
        (folder / "Assets").mkdir(parents=True)
        for part in sorted(bundle(folder, always_night)):
            jobs.setdefault((part, tuple(sorted(pose.items()))), ((part, pose, far), []))[1].append(folder / f"Assets/{part}.png")
    for (_, targets), image in zip(jobs.values(), pool.map(layer, [job for job, _ in jobs.values()])):
        for target in targets:
            image.save(target, optimize=True)


APPEARANCES = {"default": ("Icon.png", None), "dark": ("Icon-dark.png", "dark"), "tinted": ("Icon-tinted.png", "tinted")}
JOBS = {
    "AppIcon": [(WHOLE, FAR, mode) for mode in APPEARANCES],
    "AppIconHello": [(CLOSE, FAR_CLOSE, mode) for mode in APPEARANCES],
    # Night by day too.
    "AppIconNight": [(WHOLE, FAR, mode) for mode in ("dark", "dark", "tinted")],
}
# The small pictures in the app: 80 points at three pixels each.
SMALL = {"IconHello": "AppIconHello", "IconNight": "AppIconNight", "IconClassic": "AppIconClassic"}


def write(path, metadata):
    path.write_text(json.dumps({**metadata, "info": {"author": "xcode", "version": 1}}, indent=2) + "\n", newline="\n")


def appearance(entry, value):
    return {"appearances": [{"appearance": "luminosity", "value": value}], **entry} if value else entry


def main():
    drawn = {}
    with ProcessPoolExecutor(4) as pool:
        wanted = {(tuple(sorted(pose.items())), mode): (pose, far, mode) for jobs in JOBS.values() for pose, far, mode in jobs}
        for key, image in zip(wanted, pool.map(icon, wanted.values())):
            drawn[key] = image
        write_layered(pool)
    for name, jobs in JOBS.items():
        folder = ASSETS / f"{name}.appiconset"
        folder.mkdir(exist_ok=True)
        entries = []
        for (pose, _, mode), (filename, value) in zip(jobs, APPEARANCES.values()):
            drawn[(tuple(sorted(pose.items())), mode)].save(folder / filename, optimize=True)
            entries.append(appearance({"filename": filename, "idiom": "universal", "platform": "ios", "size": "1024x1024"}, value))
        write(folder / "Contents.json", {"images": entries})
    # The in-app logo (banners, Settings) is byte-identical to the 1024 px icon, with the dark icon as its dark
    # appearance, so it matches the home screen in dark mode.
    main_icon, logo = ASSETS / "AppIcon.appiconset", ASSETS / "YueJiLogo.imageset"
    (logo / "YueJiLogo.png").write_bytes((main_icon / "Icon.png").read_bytes())
    (logo / "YueJiLogo-dark.png").write_bytes((main_icon / "Icon-dark.png").read_bytes())
    for name, source in SMALL.items():
        folder = ASSETS / f"{name}.imageset"
        folder.mkdir(exist_ok=True)
        entries = []
        for value, suffix in ((None, ""), ("dark", "-dark")):
            with Image.open(ASSETS / f"{source}.appiconset/Icon{suffix}.png") as image:
                image.convert("RGB").resize((240, 240), Image.LANCZOS).save(folder / f"{name}{suffix}.png", optimize=True)
            entries.append(appearance({"filename": f"{name}{suffix}.png", "idiom": "universal", "scale": "3x"}, value))
        write(folder / "Contents.json", {"images": entries})
    with Image.open(main_icon / "Icon.png") as image:
        for scale in (2, 3):
            image.resize((60 * scale, 60 * scale), Image.LANCZOS).save(ROOT / f"YueJi/YueJiIcon@{scale}x.png", optimize=True)
    print("Wrote the app icons, their pictures in the app and the IPA/AltStore fallbacks.")


if __name__ == "__main__":
    main()
