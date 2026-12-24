"""Generate the GateRoute icon set and platform branding assets.

Everything is drawn procedurally with Pillow so alpha edges, exact dimensions
and the neon palette stay deterministic. README banners and screenshots are
rendered from the Flutter app itself (``tool/dev.sh readme-assets``).

Usage (Python 3.12 with Pillow installed)::

    python tool/generate_brand_assets.py
"""

from __future__ import annotations

import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parents[1]
FLUTTER = ROOT / "apps" / "gate_gui"
BRANDING = ROOT / "assets" / "branding"

# Palette for the neon mark, sampled from the supplied GateRoute artwork.
RING_STOPS = [
    (0.00, "#10D7A0"),
    (0.16, "#17DDA2"),
    (0.34, "#3DE879"),
    (0.50, "#9CFA4F"),
    (0.64, "#C7FF57"),
    (0.78, "#83F44C"),
    (0.90, "#3CE66C"),
    (1.00, "#19D995"),
]
PATH_STOPS = [
    (0.00, "#3DE7A3"),
    (0.45, "#78F57A"),
    (0.75, "#B9FF63"),
    (1.00, "#D8FF6B"),
]
UI_DARK_RING_STOPS = [
    (0.00, "#12D79B"),
    (0.22, "#1DDE9A"),
    (0.45, "#84F35A"),
    (0.64, "#BEFF5A"),
    (0.80, "#7BF055"),
    (0.92, "#38E276"),
    (1.00, "#16D499"),
]
UI_DARK_PATH_STOPS = [
    (0.00, "#4AE9AA"),
    (0.45, "#8BF783"),
    (0.80, "#C8FF70"),
    (1.00, "#DEFF78"),
]
UI_LIGHT_RING_STOPS = [
    (0.00, "#0A9A6C"),
    (0.22, "#0EB37C"),
    (0.45, "#4FBE45"),
    (0.64, "#84CC35"),
    (0.80, "#4DBB4A"),
    (0.92, "#1AA76D"),
    (1.00, "#0A9A6C"),
]
UI_LIGHT_PATH_STOPS = [
    (0.00, "#1AA67B"),
    (0.45, "#54BD58"),
    (0.80, "#8BC943"),
    (1.00, "#A3D046"),
]

# Centres the 1000x1000 authored artwork inside Android's 108dp canvas with the
# ring safely inside the 66dp circular safe zone.
ADAPTIVE_SCALE = 0.86


def hexrgb(value: str) -> tuple[int, int, int]:
    value = value.lstrip("#")
    return tuple(int(value[i : i + 2], 16) for i in (0, 2, 4))  # type: ignore[return-value]


def mix(a: tuple[int, int, int], b: tuple[int, int, int], t: float) -> tuple[int, int, int]:
    return tuple(round(x + (y - x) * t) for x, y in zip(a, b))  # type: ignore[return-value]


def gradient_color(stops: list[tuple[float, str]], t: float) -> tuple[int, int, int]:
    t = max(0.0, min(1.0, t))
    for (t0, c0), (t1, c1) in zip(stops, stops[1:]):
        if t0 <= t <= t1:
            local = 0.0 if t1 == t0 else (t - t0) / (t1 - t0)
            local = local * local * (3 - 2 * local)
            return mix(hexrgb(c0), hexrgb(c1), local)
    return hexrgb(stops[-1][1])


def catmull_rom(points: list[tuple[float, float]], steps: int = 20) -> list[tuple[float, float]]:
    if len(points) < 2:
        return points
    padded = [points[0], *points, points[-1]]
    out: list[tuple[float, float]] = []
    for i in range(1, len(padded) - 2):
        p0, p1, p2, p3 = padded[i - 1], padded[i], padded[i + 1], padded[i + 2]
        for j in range(steps):
            t = j / steps
            t2 = t * t
            t3 = t2 * t
            x = 0.5 * (
                (2 * p1[0])
                + (-p0[0] + p2[0]) * t
                + (2 * p0[0] - 5 * p1[0] + 4 * p2[0] - p3[0]) * t2
                + (-p0[0] + 3 * p1[0] - 3 * p2[0] + p3[0]) * t3
            )
            y = 0.5 * (
                (2 * p1[1])
                + (-p0[1] + p2[1]) * t
                + (2 * p0[1] - 5 * p1[1] + 4 * p2[1] - p3[1]) * t2
                + (-p0[1] + 3 * p1[1] - 3 * p2[1] + p3[1]) * t3
            )
            out.append((x, y))
    out.append(points[-1])
    return out


def cumulative_lengths(points: list[tuple[float, float]]) -> list[float]:
    lengths = [0.0]
    for (x0, y0), (x1, y1) in zip(points, points[1:]):
        lengths.append(lengths[-1] + math.hypot(x1 - x0, y1 - y0))
    return lengths


def draw_stroke(
    draw: ImageDraw.ImageDraw,
    points: list[tuple[float, float]],
    width: float,
    stops: list[tuple[float, str]],
    transform,
) -> None:
    """Draw a round-capped, round-joined stroke whose colour follows its length."""
    lengths = cumulative_lengths(points)
    total = lengths[-1] or 1.0
    step = max(0.6, width * 0.10)
    for i in range(len(points) - 1):
        x0, y0 = points[i]
        x1, y1 = points[i + 1]
        seg = math.hypot(x1 - x0, y1 - y0)
        n = max(1, int(seg / step))
        for k in range(n + 1):
            u = k / n
            x = x0 + (x1 - x0) * u
            y = y0 + (y1 - y0) * u
            col = gradient_color(stops, (lengths[i] + seg * u) / total)
            px, py, w = transform(x, y, width)
            draw.ellipse((px - w / 2, py - w / 2, px + w / 2, py + w / 2), fill=(*col, 255))


def draw_inner_light(draw, points, width, transform) -> None:
    """A thin luminous core down the middle of the route stroke."""
    lengths = cumulative_lengths(points)
    total = lengths[-1] or 1.0
    step = max(0.6, width * 0.16)
    for i in range(len(points) - 1):
        x0, y0 = points[i]
        x1, y1 = points[i + 1]
        seg = math.hypot(x1 - x0, y1 - y0)
        n = max(1, int(seg / step))
        for k in range(n + 1):
            u = k / n
            x = x0 + (x1 - x0) * u
            y = y0 + (y1 - y0) * u
            t = (lengths[i] + seg * u) / total
            col = mix((255, 255, 255), gradient_color(PATH_STOPS, t), 0.30)
            px, py, w = transform(x, y, width)
            draw.ellipse((px - w / 2, py - w / 2, px + w / 2, py + w / 2), fill=(*col, 175))


def render_mark(
    size: int,
    *,
    scale: float = 1.0,
    variant: str = "app",
    supersample: int = 2,
) -> Image.Image:
    """Render the ring + route mark on transparency.

    The geometry is authored in a 1000x1000 box around (500, 500):
    a gradient ring with a deliberate gap at the bottom, a curved route with
    rounded arrow head, and a glowing origin dot.
    """
    canvas_size = size * supersample
    canvas = Image.new("RGBA", (canvas_size, canvas_size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(canvas)
    k = canvas_size / 1000.0

    def tr(x: float, y: float, w: float):
        return (
            (500 + (x - 500) * scale) * k,
            (500 + (y - 500) * scale) * k,
            w * scale * k,
        )

    mono = variant == "mono"
    ui = variant in ("ui_dark", "ui_light")
    light = variant == "ui_light"

    if mono:
        ring_stops = [(0.0, "#FFFFFF"), (1.0, "#FFFFFF")]
        path_stops = ring_stops
        ring_w, route_w, arrow_w, dot_r = 50.0, 34.0, 32.0, 34.0
    elif ui:
        ring_stops = UI_LIGHT_RING_STOPS if light else UI_DARK_RING_STOPS
        path_stops = UI_LIGHT_PATH_STOPS if light else UI_DARK_PATH_STOPS
        ring_w, route_w, arrow_w, dot_r = 54.0, 34.0, 31.0, 37.0
    else:
        ring_stops, path_stops = RING_STOPS, PATH_STOPS
        ring_w, route_w, arrow_w, dot_r = 38.0, 25.0, 24.0, 34.0

    # --- Outer broken ring: lower-left (100°) clockwise through the top and
    # right side to lower-right (440°). The 20° gap sits at the bottom.
    cx, cy, r = 500.0, 500.0, 362.0
    start_deg, end_deg = 100.0, 440.0
    segments = 1600
    ring_points = []
    for i in range(segments + 1):
        deg = start_deg + (end_deg - start_deg) * i / segments
        rad = math.radians(deg)
        ring_points.append((cx + r * math.cos(rad), cy + r * math.sin(rad)))
    lengths = cumulative_lengths(ring_points)
    total = lengths[-1]
    for (x, y), length in zip(ring_points, lengths):
        col = gradient_color(ring_stops, length / total)
        px, py, w = tr(x, y, ring_w)
        draw.ellipse((px - w / 2, py - w / 2, px + w / 2, py + w / 2), fill=(*col, 255))

    # --- Route curve from the glowing origin dot to the arrow tip.
    control = [
        (338.0, 632.0),
        (415.0, 644.0),
        (462.0, 610.0),
        (486.0, 556.0),
        (510.0, 490.0),
        (536.0, 434.0),
        (577.0, 400.0),
        (626.0, 382.0),
        (672.0, 366.0),
        (708.0, 350.0),
    ]
    route = catmull_rom(control, steps=24)
    draw_stroke(draw, route, route_w, path_stops, tr)
    if not (mono or ui):
        draw_inner_light(draw, route, route_w * 0.30, tr)

    # --- Arrow head (two rounded wings meeting at the tip).
    tip = (708.0, 350.0)
    draw_stroke(draw, catmull_rom([(635.0, 332.0), tip], steps=10), arrow_w, path_stops, tr)
    draw_stroke(draw, catmull_rom([(667.0, 400.0), tip], steps=10), arrow_w, path_stops, tr)
    px, py, w = tr(*tip, arrow_w)
    draw.ellipse((px - w / 2, py - w / 2, px + w / 2, py + w / 2), fill=(*hexrgb("#C6FF63"), 255))

    # --- Origin dot: bright core with a lime rim.
    dot_x, dot_y = 338.0, 632.0
    px, py, outer_d = tr(dot_x, dot_y, dot_r * 2)
    if mono:
        draw.ellipse((px - outer_d / 2, py - outer_d / 2, px + outer_d / 2, py + outer_d / 2), fill="white")
    else:
        rim, middle, core = (
            ("#7FC445", "#DDF5C7", "#F7FFEF") if light else ("#A7FC58", "#E4FFCC", "#FFFFFC")
        )
        draw.ellipse((px - outer_d / 2, py - outer_d / 2, px + outer_d / 2, py + outer_d / 2), fill=(*hexrgb(rim), 255))
        middle_d = tr(dot_x, dot_y, dot_r * 1.72)[2]
        draw.ellipse((px - middle_d / 2, py - middle_d / 2, px + middle_d / 2, py + middle_d / 2), fill=(*hexrgb(middle), 255))
        core_d = tr(dot_x, dot_y, dot_r * 1.26)[2]
        draw.ellipse((px - core_d / 2, py - core_d / 2, px + core_d / 2, py + core_d / 2), fill=(*hexrgb(core), 255))

    return canvas.resize((size, size), Image.Resampling.LANCZOS)


def rounded_mask(size: int, radius_ratio: float = 0.225) -> Image.Image:
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, size - 1, size - 1), radius=int(size * radius_ratio), fill=255)
    return mask


def render_app_icon(size: int) -> Image.Image:
    """Render the rounded-square app icon with soft neon bloom."""
    s = size
    bg = Image.new("RGBA", (s, s), (*hexrgb("#020806"), 255))
    lift = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    ImageDraw.Draw(lift).ellipse((s * 0.16, s * 0.10, s * 0.84, s * 0.80), fill=(*hexrgb("#0B2317"), 255))
    bg = Image.alpha_composite(bg, lift.filter(ImageFilter.GaussianBlur(s * 0.10)))
    pocket = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    ImageDraw.Draw(pocket).ellipse((s * 0.18, s * 0.48, s * 0.58, s * 0.88), fill=(*hexrgb("#062E24"), 190))
    bg = Image.alpha_composite(bg, pocket.filter(ImageFilter.GaussianBlur(s * 0.12)))

    mark = render_mark(s, scale=1.0, variant="app", supersample=2)
    for blur_ratio, opacity in ((0.060, 0.55), (0.024, 0.85)):
        aura = mark.filter(ImageFilter.GaussianBlur(s * blur_ratio))
        aura.putalpha(aura.getchannel("A").point(lambda a, opacity=opacity: min(255, round(a * opacity))))
        bg = Image.alpha_composite(bg, aura)
    bg = Image.alpha_composite(bg, mark)

    rim = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    inset = max(2, round(s * 0.006))
    ImageDraw.Draw(rim).rounded_rectangle(
        (inset, inset, s - 1 - inset, s - 1 - inset),
        radius=int(s * 0.225) - inset,
        outline=(61, 82, 71, 150),
        width=max(2, round(s * 0.0035)),
    )
    bg = Image.alpha_composite(bg, rim)
    bg.putalpha(rounded_mask(s, 0.225))
    return bg


def resize(source: Image.Image, size: int) -> Image.Image:
    return source.resize((size, size), Image.Resampling.LANCZOS)


def save_png(image: Image.Image, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    image.save(path, format="PNG", optimize=True)


def save_ico(source: Image.Image, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    source.save(path, format="ICO", sizes=[(n, n) for n in (16, 24, 32, 48, 64, 128, 256)])


def save_icns(source: Image.Image, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    frames = [resize(source, n) for n in (16, 32, 64, 128, 256, 512, 1024)]
    frames[-1].save(path, format="ICNS", append_images=frames[:-1])


def save_android(app_icon: Image.Image) -> None:
    resources = FLUTTER / "android" / "app" / "src" / "main" / "res"
    density_sizes = {
        "mdpi": 108,
        "hdpi": 162,
        "xhdpi": 216,
        "xxhdpi": 324,
        "xxxhdpi": 432,
    }
    for density, canvas in density_sizes.items():
        mipmap = resources / f"mipmap-{density}"
        mipmap.mkdir(parents=True, exist_ok=True)
        foreground = render_mark(canvas, scale=ADAPTIVE_SCALE, variant="app", supersample=2)
        save_png(foreground, mipmap / "ic_launcher_foreground.png")
        monochrome = render_mark(canvas, scale=ADAPTIVE_SCALE, variant="mono", supersample=2)
        save_png(monochrome, mipmap / "ic_launcher_monochrome.png")

        drawable = resources / f"drawable-{density}"
        drawable.mkdir(parents=True, exist_ok=True)
        notification_size = round(canvas * 24 / 108)
        notification = render_mark(
            notification_size,
            scale=ADAPTIVE_SCALE,
            variant="mono",
            supersample=4,
        )
        save_png(notification, drawable / "ic_stat_gate.png")

        # 320x180dp TV banner, scaled to each density like Android expects.
        banner_w = round(320 * canvas / 108)
        banner_h = round(180 * canvas / 108)
        banner = Image.new("RGBA", (banner_w, banner_h), (*hexrgb("#04100C"), 255))
        bd = ImageDraw.Draw(banner)
        bd.ellipse(
            (banner_w * 0.50, -banner_h * 0.50, banner_w * 1.10, banner_h * 1.10),
            fill=(*hexrgb("#0A2017"), 255),
        )
        icon_size = round(banner_h * 0.68)
        icon = resize(app_icon, icon_size)
        banner.alpha_composite(icon, (round(banner_w * 0.09), (banner_h - icon_size) // 2))
        try:
            title_font = ImageFont.truetype("C:/Windows/Fonts/segoeuib.ttf", round(banner_h * 0.25))
            subtitle_font = ImageFont.truetype("C:/Windows/Fonts/segoeui.ttf", round(banner_h * 0.10))
        except OSError:
            title_font = ImageFont.load_default(size=round(banner_h * 0.25))
            subtitle_font = ImageFont.load_default(size=round(banner_h * 0.10))
        text_x = round(banner_w * 0.09 + icon_size + banner_w * 0.055)
        bd.text((text_x, banner_h * 0.24), "GateRoute", fill=(240, 255, 244, 255), font=title_font)
        bd.text((text_x + 2, banner_h * 0.57), "Native WARP client", fill=(154, 196, 176, 255), font=subtitle_font)
        save_png(banner, drawable / "tv_banner.png")


def save_macos(app_icon: Image.Image, mono_mark: Image.Image) -> None:
    app_icons = FLUTTER / "macos" / "Runner" / "Assets.xcassets" / "AppIcon.appiconset"
    for size in (16, 32, 64, 128, 256, 512, 1024):
        save_png(resize(app_icon, size), app_icons / f"app_icon_{size}.png")

    menu_icons = FLUTTER / "macos" / "Runner" / "Assets.xcassets" / "MenuBarMark.imageset"
    for scale in (1, 2):
        size = 20 * scale
        mark = resize(mono_mark, size * 4)
        # Keep the menu bar mark light: thicken the outline by one supersampled
        # pixel (the macOS template mask only cares about coverage, not colour).
        alpha = mark.getchannel("A").filter(ImageFilter.MaxFilter(3)).resize((size, size), Image.Resampling.LANCZOS)
        image = Image.new("RGBA", (size, size), "black")
        image.putalpha(alpha)
        save_png(image, menu_icons / f"menu_bar_{scale}x.png")


def save_windows(app_icon: Image.Image) -> None:
    save_ico(app_icon, FLUTTER / "windows" / "runner" / "resources" / "app_icon.ico")


def save_ui_icons() -> None:
    destination = FLUTTER / "assets" / "branding"
    save_png(render_mark(256, scale=0.88, variant="ui_light", supersample=4), destination / "gate-ui-icon.png")
    save_png(render_mark(256, scale=0.88, variant="ui_dark", supersample=4), destination / "gate-ui-icon-dark.png")


def main() -> None:
    master = render_app_icon(1600)
    save_png(master, BRANDING / "gate-app-icon.png")
    save_ico(master, BRANDING / "gate-app-icon.ico")
    save_icns(master, BRANDING / "gate-app-icon.icns")
    save_windows(master)
    save_android(master)
    mono = render_mark(1024, scale=ADAPTIVE_SCALE, variant="mono", supersample=2)
    save_macos(master, mono)
    save_ui_icons()
    print("GateRoute brand assets written.")


if __name__ == "__main__":
    main()
