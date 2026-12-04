#!/usr/bin/env python3
"""Build the layered HarmonyOS app icon from the upstream release icon.

HarmonyOS wants two 1024x1024 PNG layers, foreground (real transparency) and
background (no transparent pixels at all), and the system applies the squircle
mask and the parallax itself, so nothing here may bake in rounded corners.

The artwork is upstream's own release icon (``Packaging/resources/icon.png``,
the file the Windows and Linux packages use), cropped to its opaque box and
upscaled with *premultiplied* alpha: a plain LANCZOS on straight RGBA smears
the transparent black outside the silhouette into a dark fringe. The plate is
reused byte-for-byte from HRA20K so the two ports share one charcoal gradient.

Checks printed at the end are the ones the store review actually looks at:
background alpha, opaque-pixel radius against the squircle and full-circle
masks, and the start icon's corner alpha.

Usage: python3 ohos/tools/make_app_icon.py [--content 680] [--out DIR]
"""

import argparse
import os

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC_ICON = os.path.join(ROOT, "DevilutionX-ohos/Packaging/resources/icon.png")
# The charcoal plate is frozen into the repo so the icon can be rebuilt without a
# second checkout of the project it came from; override with HDEVILUTIONX_ICON_PLATE.
PLATE = os.environ.get("HDEVILUTIONX_ICON_PLATE",
                       os.path.join(ROOT, "ohos/tools/assets/plate_1024.png"))
MEDIA = [os.path.join(ROOT, "AppScope/resources/base/media"),
         os.path.join(ROOT, "entry/src/main/resources/base/media")]


def premultiplied_resize(im, size):
    """LANCZOS in premultiplied space, then un-premultiply, so edges stay clean."""
    px = im.convert("RGBA").getdata()
    w, h = im.size
    buf = bytearray(w * h * 4)
    for i, (r, g, b, a) in enumerate(px):
        buf[i * 4:i * 4 + 4] = bytes((r * a // 255, g * a // 255, b * a // 255, a))
    prem = Image.frombytes("RGBA", (w, h), bytes(buf))
    prem = prem.resize(size, Image.LANCZOS)
    out = Image.new("RGBA", prem.size)
    out.putdata([(min(r * 255 // a, 255) if a else 0,
                  min(g * 255 // a, 255) if a else 0,
                  min(b * 255 // a, 255) if a else 0,
                  a) for r, g, b, a in prem.getdata()])
    return out


def squircle_mask(size, radius_fraction, exponent=5.0):
    """The launcher's rounded-square mask (24% corner radius, superellipse).

    The square minus four corner quadrants: a pixel is outside only when it is
    beyond ``radius_fraction`` of the half-size from both axes *and* outside the
    corner arc of that same radius.
    """
    half = size / 2.0
    inner = 1.0 - radius_fraction
    n = exponent
    data = []
    for y in range(size):
        b = abs(y + 0.5 - half) / half
        for x in range(size):
            a = abs(x + 0.5 - half) / half
            if a <= inner or b <= inner:
                data.append(255)
                continue
            ca = (a - inner) / radius_fraction
            cb = (b - inner) / radius_fraction
            data.append(255 if ca ** n + cb ** n <= 1.0 else 0)
    m = Image.new("L", (size, size))
    m.putdata(data)
    return m


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--content", type=int, default=680,
                    help="long side of the artwork in the 1024 canvas")
    ap.add_argument("--out", default=os.path.join(ROOT, "build/icon"),
                    help="where the store-sized PNGs are written")
    args = ap.parse_args()
    STORE_DIR = args.out

    art = Image.open(SRC_ICON).convert("RGBA")
    box = art.split()[-1].getbbox()
    crop = art.crop(box)
    scale = args.content / max(crop.size)
    size = (round(crop.width * scale), round(crop.height * scale))
    mark = premultiplied_resize(crop, size)
    print("source bbox %s -> content %s (scale %.3f)" % (box, size, scale))

    plate = Image.open(PLATE).convert("RGB")
    assert plate.size == (1024, 1024), plate.size
    fg = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
    fg.alpha_composite(mark, ((1024 - size[0]) // 2, (1024 - size[1]) // 2))
    composite = plate.convert("RGBA")
    composite.alpha_composite(fg)

    for media in MEDIA:
        os.makedirs(media, exist_ok=True)
        plate.save(os.path.join(media, "background.png"))          # RGB, no alpha
        fg.save(os.path.join(media, "foreground.png"))
    start = composite.copy()
    start = start.resize((144, 144), Image.LANCZOS)
    smask = squircle_mask(144, 0.24)
    start.putalpha(smask)
    for media in MEDIA:
        start.save(os.path.join(media, "startIcon.png"))

    os.makedirs(STORE_DIR, exist_ok=True)
    composite.convert("RGB").save(os.path.join(STORE_DIR, "hdevilutionx_icon_1024.png"))
    composite.convert("RGB").resize((216, 216), Image.LANCZOS).save(
        os.path.join(STORE_DIR, "hdevilutionx_icon_216.png"))
    for scale_preview in (512, 288, 144, 96, 48):
        composite.convert("RGB").resize((scale_preview, scale_preview), Image.LANCZOS).save(
            os.path.join(STORE_DIR, "preview_%d.png" % scale_preview))

    # ---- checks -------------------------------------------------------------
    print("background: %s mode=%s (no alpha channel)" % (plate.size, plate.mode))
    opaque = fg.split()[-1].point(lambda v: 255 if v > 0 else 0)
    bbox = opaque.getbbox()
    maxr = 0.0
    for x, y in ((bbox[0], bbox[1]), (bbox[2] - 1, bbox[1]),
                 (bbox[0], bbox[3] - 1), (bbox[2] - 1, bbox[3] - 1)):
        maxr = max(maxr, ((x + 0.5 - 512) ** 2 + (y + 0.5 - 512) ** 2) ** 0.5)
    transparent = sum(1 for v in opaque.getdata() if v == 0)
    print("foreground bbox %s, corner radius %.1f/512, transparent %.1f%%"
          % (bbox, maxr, 100.0 * transparent / (1024 * 1024)))
    full_circle = Image.new("L", (1024, 1024), 0)
    ImageDraw.Draw(full_circle).ellipse((0, 0, 1023, 1023), fill=255)
    print("opaque pixels outside a full-circle mask: %d"
          % count_outside(opaque, full_circle))
    print("opaque pixels outside the 24%% squircle mask: %d"
          % count_outside(opaque, squircle_mask(1024, 0.24)))
    print("startIcon corner alpha: %d" % start.split()[-1].getpixel((0, 0)))


def count_outside(mask, shape):
    """How many opaque pixels the given launcher mask would cut away."""
    from PIL import ImageChops
    return sum(1 for v in ImageChops.multiply(mask, ImageChops.invert(shape))
               .getdata() if v)


if __name__ == "__main__":
    main()
