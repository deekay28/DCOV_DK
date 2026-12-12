#!/usr/bin/env python3
"""Makes every DCOV app icon from ONE source picture.

    python3 tool/make_icons.py                         # uses tool/branding/app_icon_source.png
    python3 tool/make_icons.py path/to/my_logo.png     # any PNG/JPG, ideally >= 1024x1024
    python3 tool/make_icons.py first.png second.png    # also the second (switchable) icon

The CI build runs this automatically, so to change a logo you only replace
tool/branding/app_icon_source.png (main icon) or app_icon_source_2.png (the
second icon the user can switch to in Settings -> App icon). See
docs/CHANGE_APP_ICON.md.

Two kinds of source picture are handled:

* **Emblem / logo on a plain colour** (e.g. a gold crest on a red disc): the
  plain colour becomes the icon background and the emblem is cut out as the
  foreground, sized to Android's adaptive-icon safe zone. The phone's launcher
  then shapes it (circle, squircle, rounded square) like any professional app,
  and Android 13+ "themed icons" get a one-colour version.
* **Photograph** (no dominant plain colour): centre-cropped to a square and used
  full-bleed as the icon background.

Outputs (all under tool/branding/):
  android/mipmap-*/ic_launcher.png, ic_launcher_round.png     Android 7 and older
  android/mipmap-*/ic_launcher_foreground.png, _background.png, _monochrome.png
  android/mipmap-anydpi-v26/ic_launcher.xml, ic_launcher_round.xml   Android 8+
  icon_512.png, icon_1024.png       store / web size
  app_icon.ico                      Windows
  ../../assets/branding/app_logo.png   logo shown inside the app (About, sign-in)
"""
from __future__ import annotations

import sys
from collections import Counter
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

HERE = Path(__file__).resolve().parent
BRAND = HERE / "branding"
APP_ASSETS = HERE.parent / "assets" / "branding"
DEFAULT_SOURCE = BRAND / "app_icon_source.png"
# Second icon, chosen in the app under Settings -> App icon.
SECOND_SOURCE = BRAND / "app_icon_source_2.png"

# Android densities: legacy icon is 48dp, adaptive layers are 108dp.
DENSITIES = {"mdpi": 1.0, "hdpi": 1.5, "xhdpi": 2.0, "xxhdpi": 3.0, "xxxhdpi": 4.0}
WORK = 1024              # working canvas = 108dp
# Background behind a logo whose own background is transparent.
TRANSPARENT_BG = (11, 26, 58)
SAFE_DIAMETER_DP = 64    # keep the emblem inside the 66dp safe circle, small margin

ADAPTIVE_XML = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@mipmap/{p}_background"/>
    <foreground android:drawable="@mipmap/{p}_foreground"/>
{mono}</adaptive-icon>
"""
MONO_LINE = '    <monochrome android:drawable="@mipmap/{p}_monochrome"/>\n'


def _pixels(im: Image.Image):
    f = getattr(im, "get_flattened_data", None)
    return list(f() if f else im.getdata())


def dominant_colour(img: Image.Image) -> tuple[tuple[int, int, int], float]:
    """Most common opaque colour (quantised) and its share of opaque pixels."""
    small = img.resize((200, 200))
    opaque = [p[:3] for p in _pixels(small) if p[3] > 200]
    if not opaque:
        return (0, 0, 0), 0.0
    q = Counter((r // 8, g // 8, b // 8) for r, g, b in opaque)
    (key, n) = q.most_common(1)[0]
    members = [p for p in opaque if (p[0] // 8, p[1] // 8, p[2] // 8) == key]
    avg = tuple(sum(c[i] for c in members) // len(members) for i in range(3))
    return avg, n / len(opaque)


def cut_out(img: Image.Image, bg: tuple[int, int, int]) -> Image.Image:
    """Everything that is not the background colour, with clean anti-aliased edges."""
    rgb = img.convert("RGB")
    src_alpha = img.getchannel("A")
    solid = Image.new("RGB", img.size, bg)
    diff = ImageChops.difference(rgb, solid)
    # Distance from the background colour -> foreground alpha.
    r, g, b = diff.split()
    dist = ImageChops.add(ImageChops.add(r, g, 0.5), b, 1.0)  # ~ (r+g)/2 + b, 0..255
    ref = max(1, sorted(_pixels(dist))[int(dist.width * dist.height * 0.995)])
    alpha = dist.point(lambda v: min(255, int(v * 255 / ref)))
    alpha = ImageChops.multiply(alpha, src_alpha)
    # Un-mix the background from edge pixels so no red fringe remains.
    out = Image.new("RGBA", img.size)
    px, ap, op = rgb.load(), alpha.load(), out.load()
    for y in range(img.height):
        for x in range(img.width):
            a = ap[x, y]
            if a == 0:
                continue
            f = a / 255
            c = px[x, y]
            op[x, y] = tuple(max(0, min(255, int((c[i] - (1 - f) * bg[i]) / f))) for i in range(3)) + (a,)
    return out


def outline_radius(fg: Image.Image) -> float:
    """Distance from the centre to the furthest clearly visible pixel."""
    a = fg.getchannel("A").resize((256, 256 * fg.height // max(1, fg.width) or 1))
    sx, sy = fg.width / a.width, fg.height / a.height
    cx, cy = fg.width / 2, fg.height / 2
    px, best = a.load(), 0.0
    for y in range(a.height):
        for x in range(a.width):
            if px[x, y] > 64:
                best = max(best, ((x * sx - cx) ** 2 + (y * sy - cy) ** 2) ** 0.5)
    return best


def fill_holes_colour(fg: Image.Image) -> Image.Image:
    """After thickening, give newly opaque pixels the colour of their neighbours."""
    rgb = fg.convert("RGB").filter(ImageFilter.MaxFilter(5))
    out = rgb.copy()
    out.putalpha(fg.getchannel("A"))
    return out


def circle_mask(size: int) -> Image.Image:
    m = Image.new("L", (size * 4, size * 4), 0)
    ImageDraw.Draw(m).ellipse((0, 0, size * 4 - 1, size * 4 - 1), fill=255)
    return m.resize((size, size), Image.LANCZOS)


def build(src: Path, prefix: str) -> tuple[Image.Image, Image.Image]:
    """Writes the Android icon set named [prefix] (ic_launcher / ic_launcher_alt)."""
    img = Image.open(src).convert("RGBA")
    alpha = img.getchannel("A")
    clear = sum(1 for v in _pixels(alpha.resize((200, 200))) if v < 16) / 40000
    # A round emblem has ~21% transparent corners; a cut-out logo has much more.
    if clear >= 0.30:
        # Transparent background (a cut-out logo): keep the whole logo, pad it
        # to a square, and put it on the dark navy brand background.
        img = img.crop(alpha.point(lambda v: 255 if v > 16 else 0).getbbox())
        side = max(img.size)
        sq = Image.new("RGBA", (side, side), (0, 0, 0, 0))
        sq.paste(img, ((side - img.width) // 2, (side - img.height) // 2), img)
        work = sq.resize((WORK, WORK), Image.LANCZOS)
        k = (SAFE_DIAMETER_DP / 2 / 108 * WORK) / max(1.0, outline_radius(work))
        fg = work.resize((max(1, round(WORK * k)), max(1, round(WORK * k))), Image.LANCZOS)
        layer_fg = Image.new("RGBA", (WORK, WORK), (0, 0, 0, 0))
        layer_fg.paste(fg, ((WORK - fg.width) // 2, (WORK - fg.height) // 2), fg)
        layer_bg = Image.new("RGBA", (WORK, WORK), TRANSPARENT_BG + (255,))
        mono = Image.new("RGBA", (WORK, WORK), (255, 255, 255, 0))
        mono.putalpha(layer_fg.getchannel("A"))
        print(f"{prefix}: cut-out logo mode ({clear:.0%} transparent), navy background")
        return _write(prefix, layer_bg, layer_fg, mono)

    # Square it (centre crop).
    s = min(img.size)
    img = img.crop(((img.width - s) // 2, (img.height - s) // 2,
                    (img.width + s) // 2, (img.height + s) // 2))
    work = img.resize((WORK, WORK), Image.LANCZOS)

    bg, share = dominant_colour(work)
    emblem = share >= 0.35
    if emblem:
        fg = cut_out(work, bg)
        box = fg.getchannel("A").point(lambda v: 255 if v > 24 else 0).getbbox()
        fg = fg.crop(box)
        # Fine line-art vanishes at launcher size: thicken it slightly.
        fg.putalpha(fg.getchannel("A").filter(ImageFilter.MaxFilter(5)))
        fg = fill_holes_colour(fg)
        # Scale so the furthest visible pixel sits on the edge of the safe circle.
        k = (SAFE_DIAMETER_DP / 2 / 108 * WORK) / max(1.0, outline_radius(fg))
        fg = fg.resize((max(1, round(fg.width * k)), max(1, round(fg.height * k))), Image.LANCZOS)
        layer_fg = Image.new("RGBA", (WORK, WORK), (0, 0, 0, 0))
        layer_fg.paste(fg, ((WORK - fg.width) // 2, (WORK - fg.height) // 2), fg)
        layer_bg = Image.new("RGBA", (WORK, WORK), bg + (255,))
        mono = Image.new("RGBA", (WORK, WORK), (255, 255, 255, 0))
        mono.putalpha(layer_fg.getchannel("A"))
        print(f"{prefix}: emblem mode, background #{bg[0]:02X}{bg[1]:02X}{bg[2]:02X} ({share:.0%} of picture)")
    else:
        layer_fg = Image.new("RGBA", (WORK, WORK), (0, 0, 0, 0))
        layer_bg = Image.alpha_composite(Image.new("RGBA", (WORK, WORK), (255, 255, 255, 255)), work)
        mono = None
        print(f"{prefix}: photo mode, picture used full-bleed")
    return _write(prefix, layer_bg, layer_fg, mono)


def _write(prefix: str, layer_bg: Image.Image, layer_fg: Image.Image,
           mono: Image.Image | None) -> tuple[Image.Image, Image.Image]:
    full = Image.alpha_composite(layer_bg, layer_fg)          # 108dp square
    # Legacy (48dp) icon = the visible 72dp centre of the adaptive icon, in a circle.
    inner = full.crop((WORK // 6, WORK // 6, WORK - WORK // 6, WORK - WORK // 6))
    round_icon = inner.copy()
    round_icon.putalpha(ImageChops.multiply(inner.getchannel("A"), circle_mask(inner.width)))

    android = BRAND / "android"
    for name, k in DENSITIES.items():
        d = android / f"mipmap-{name}"
        d.mkdir(parents=True, exist_ok=True)
        legacy, layer = round(48 * k), round(108 * k)
        round_icon.resize((legacy, legacy), Image.LANCZOS).save(d / f"{prefix}.png")
        round_icon.resize((legacy, legacy), Image.LANCZOS).save(d / f"{prefix}_round.png")
        layer_fg.resize((layer, layer), Image.LANCZOS).save(d / f"{prefix}_foreground.png")
        layer_bg.resize((layer, layer), Image.LANCZOS).save(d / f"{prefix}_background.png")
        mono_file = d / f"{prefix}_monochrome.png"
        if mono is not None:
            mono.resize((layer, layer), Image.LANCZOS).save(mono_file)
        elif mono_file.exists():
            mono_file.unlink()
    anydpi = android / "mipmap-anydpi-v26"
    anydpi.mkdir(parents=True, exist_ok=True)
    xml = ADAPTIVE_XML.format(p=prefix, mono=MONO_LINE.format(p=prefix) if mono is not None else "")
    (anydpi / f"{prefix}.xml").write_text(xml)
    (anydpi / f"{prefix}_round.xml").write_text(xml)
    return inner, round_icon


def main() -> None:
    src = Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT_SOURCE
    src2 = Path(sys.argv[2]) if len(sys.argv) > 2 else SECOND_SOURCE
    if not src2.exists():
        src2 = src  # no second picture: both choices show the first icon
    inner, round_icon = build(src, "ic_launcher")
    _, round_alt = build(src2, "ic_launcher_alt")

    inner.resize((512, 512), Image.LANCZOS).save(BRAND / "icon_512.png")
    inner.resize((1024, 1024), Image.LANCZOS).save(BRAND / "icon_1024.png")
    round_icon.resize((256, 256), Image.LANCZOS).save(
        BRAND / "app_icon.ico", sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64),
                                       (128, 128), (256, 256)])
    APP_ASSETS.mkdir(parents=True, exist_ok=True)
    round_icon.resize((512, 512), Image.LANCZOS).save(APP_ASSETS / "app_logo.png")
    round_alt.resize((512, 512), Image.LANCZOS).save(APP_ASSETS / "app_logo_alt.png")
    print(f"icons written from {src} and {src2}")


if __name__ == "__main__":
    main()
