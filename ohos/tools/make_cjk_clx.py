#!/usr/bin/env python3
"""Generate the CJK CLX glyph atlases used by the Chinese UI.

The engine renders every glyph as a CLX sprite list (Source/engine/render/
text_render.cpp loads ``fonts\\<lang>\\<size>-<row>.clx``, one file per Unicode
row of 256 code points).  Upstream ships the CJK rows inside fonts.mpq, which
is 58 MB and cannot be redistributed with this HAP, so the rows that the
Chinese catalog actually needs are rasterized here from an OFL licensed face
and packaged as loose assets instead.

Container layout, as written by Source/utils/cel_to_clx.cpp and read by
Source/engine/clx_sprite.hpp:

    uint32 numSprites             (256)
    uint32 offsets[numSprites+1]  (absolute file offsets, offsets[0] == 1032)
    per sprite: uint16 headerSize (6), uint16 width, uint16 height
                then the pixel runs

Pixel runs are emitted bottom row first with no row terminator, so a run that
overruns a line continues on the line above; the renderer tracks that overrun
itself (GetSkipSize).  The pixel value is an index into the palette font ramp
0xC0..0xCF.  The .trn tables map it to the requested text colour and the ramp
runs from LIGHT to DARK: fonts/goldui.trn maps 0xC0 to palette 176 =
rgb(255,227,164) and 0xCF to 191 = rgb(20,11,0), so a *low* index is a bright
pixel.  Upstream's Latin glyphs put the stroke body at 0xC9..0xCD and use 0xCF
only for the engraved dark edge.

``--preview`` draws a string back out of the generated files through the real
``goldui.trn`` + ``ui_art/diablo.pal`` pipeline, so what is judged offline is
what the device composites.
"""

import argparse
import collections
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from po_to_gmo import parse_po  # noqa: E402

from PIL import Image, ImageDraw, ImageFont  # noqa: E402

# GameFontTables from Source/engine/render/text_render.cpp.
#   height:   row height of the matching Latin atlas, measured from the
#             packaged fonts/<size>-00.clx, so CJK shares the Latin box.
#   baseline: bottom row index (from the bottom) of the Latin cap height.
#   cap:      Latin cap height, used to pick a CJK point size of equal weight.
#   lineHeight: the line box the engine uses for CJK text at this size.
#   advance:  cell width; CJK is full width, so the ink is centred in a
#             constant cell instead of trimmed tight.
FONTS = {
    12: dict(height=20, baseline=4, cap=12, lineHeight=16, advance=15),
    22: dict(height=22, baseline=5, cap=11, lineHeight=22, advance=14),
    24: dict(height=32, baseline=7, cap=18, lineHeight=26, advance=22),
    30: dict(height=38, baseline=9, cap=20, lineHeight=38, advance=26),
    42: dict(height=54, baseline=13, cap=28, lineHeight=42, advance=36),
    46: dict(height=64, baseline=15, cap=34, lineHeight=50, advance=44),
}

# IsCJK() is row 0x30..0x9f and IsHangul() 0xac..0xd7 in text_render.cpp.
# Row 0xff is added for the full width forms ！ ？ （ ） ： that the Chinese
# catalog uses.  Row 0x20 (dashes, curly quotes, ellipsis) is deliberately not
# generated: the packaged Latin atlases already cover it for every size, and
# FontStack prefers an override glyph only when its width is non-zero.
CJK_ROWS = set(range(0x30, 0xA0)) | set(range(0xAC, 0xD8)) | {0xFF}

# Coverage -> ramp index.  The stroke body must sit at the *bright* end of the
# ramp and the antialiased fringe must fade towards the dark background; mapping
# coverage upwards instead puts a near-black core inside a light outline, which
# reads as hollow wireframe text.  The band follows the packaged Latin atlases so
# a mixed Chinese/English line keeps one colour.
SHADE_STEPS = ((180, 0xC6), (100, 0xC8), (40, 0xCB))


def shade_lut(steps=SHADE_STEPS):
    lut = [0] * 256
    for a in range(256):
        for floor, value in steps:
            if a >= floor:
                lut[a] = value
                break
    return lut


SHADE_LUT = shade_lut()


def charset_from_po(path, extra=""):
    chars = set(extra)
    for entry in parse_po(path):
        if not entry["id"] or "fuzzy" in entry["flags"]:
            continue
        for value in entry["str"]:
            for ch in value:
                if ord(ch) != 0x200B and (ord(ch) >> 8) in CJK_ROWS:
                    chars.add(ch)
    return chars


def gb2312_level1():
    """GB2312 一级字（0xB0A1-0xD7F9）：3755 个拼音序常用字，够起中文名。"""
    chars = set()
    for hi in range(0xB0, 0xD8):
        for lo in range(0xA1, 0xFF):
            try:
                ch = bytes([hi, lo]).decode("gb2312")
            except UnicodeDecodeError:
                continue
            if len(ch) == 1 and (ord(ch) >> 8) in CJK_ROWS:
                chars.add(ch)
    return chars


def emit_transparent(width, out):
    while width >= 0x7F:
        out.append(0x7F)
        width -= 0x7F
    if width:
        out.append(width)


def emit_fill(color, width, out):
    while width >= 0x3F:
        out.append(0x80)
        out.append(color)
        width -= 0x3F
    if width:
        out.append(0xBF - width)
        out.append(color)


def emit_pixels(pixels, out):
    i = 0
    while len(pixels) - i >= 0x41:
        out.append(0xBF)
        out.extend(pixels[i:i + 0x41])
        i += 0x41
    rest = pixels[i:]
    if rest:
        out.append(256 - len(rest))
        out.extend(rest)


def encode(flat, width, height):
    """Encode width*height palette indices, bottom row first.

    Ports AppendClxPixelsOrFillRun: a constant run of three or more becomes a
    fill command, anything else stays literal.
    """
    out = bytearray()
    transparent = 0
    i = 0
    total = width * height
    while i < total:
        if flat[i] == 0:
            transparent += 1
            i += 1
            continue
        j = i
        while j < total and flat[j] != 0:
            j += 1
        segment = flat[i:j]
        i = j
        emit_transparent(transparent, out)
        transparent = 0
        k = 0
        lit_start = 0
        while k < len(segment):
            run = 1
            while k + run < len(segment) and segment[k + run] == segment[k]:
                run += 1
            if run >= 3:
                emit_pixels(segment[lit_start:k], out)
                emit_fill(segment[k], run, out)
                k += run
                lit_start = k
            else:
                k += run
        emit_pixels(segment[lit_start:], out)
    emit_transparent(transparent, out)
    return bytes(out)


def render_mask(ch, font):
    """Return (tight ink crop, rows the ink bottom floats above the baseline).

    The offset has to come from the raster, not from ``getbbox``: for 一 PIL
    reports a box that reaches the baseline even though the only ink is two rows
    of stroke nine rows higher, and trusting the box is what turned 一 into an
    underscore.
    """
    box = font.getbbox(ch)
    if not box:
        return None
    ascent, descent = font.getmetrics()
    w, h = max(1, box[2] - box[0]), max(1, box[3] - box[1])
    img = Image.new("L", (w + 8, ascent + descent + 8), 0)
    ImageDraw.Draw(img).text((4 - box[0], 4), ch, font=font, fill=255)
    bbox = img.getbbox()
    if bbox is None:
        return None
    return img.crop(bbox), (4 + ascent) - (bbox[3] - 1)


def place(ch, font, metrics, lut=None):
    """Return (width, height, grid) for one code point, or None if unused.

    Every glyph fills the same cell width, so CJK spacing is even and narrow
    punctuation such as 。 keeps its full em of room; the renderer advances by
    the sprite width, so the cell *is* the advance.
    """
    if lut is None:
        lut = SHADE_LUT
    height, advance, baseline = metrics["height"], metrics["advance"], metrics["baseline"]
    result = render_mask(ch, font)
    if result is None:
        return None
    mask, above = result
    mw, mh = mask.size
    room = height - baseline
    if mh + above > room:
        # Scale down rather than let the ink cross into the next line box.
        ratio = room / (mh + above)
        advance = max(1, int(advance * ratio))
        height = max(1, int(height * ratio))
        mask = mask.resize((max(1, int(mw * ratio)), max(1, int(mh * ratio))))
        mw, mh = mask.size
        above = int(round(above * ratio))
    if mw > advance:
        mask = mask.resize((advance, mh))
        mw = advance
    left = (advance - mw) // 2
    # The font baseline, not the ink bottom, is what lands on the Latin baseline
    # row: glyphs that touch the baseline (上 个 中) keep the position they always
    # had, while a floating stroke (一 二 三) stays where the typeface put it.
    top = height - baseline - above - mh
    if top < 0:
        top = 0
    if top + mh > height:
        top = height - mh
    grid = [[0] * advance for _ in range(height)]
    px = mask.load()
    for y in range(mh):
        row = top + y
        if row >= height:
            break
        for x in range(mw):
            grid[row][left + x] = lut[px[x, y]]
    if not any(any(row) for row in grid):
        return None
    return advance, height, grid


def make_slot(ch, font, metrics):
    result = place(ch, font, metrics)
    if result is None:
        return None
    width, height, grid = result
    # CLX has no row terminator and the renderer walks the stream from the
    # bottom row up (DoRenderBackwardsClipY), so the top row must go last.
    flat = [v for row in reversed(grid) for v in row]
    return (width, height, encode(flat, width, height))


def build_row(rows_needed, chars_by_row, metrics, font):
    sprites = []
    for slot in range(256):
        ch = chr((rows_needed << 8) | slot)
        result = make_slot(ch, font, metrics) if ch in chars_by_row.get(rows_needed, ()) else None
        # An unused slot is still a real sprite: zero width, full row height.
        sprites.append(result if result else (0, metrics["height"], b""))
    header = struct.pack("<I", 256)
    pos = 4 + 257 * 4
    offsets = bytearray()
    body = bytearray()
    for w, h, data in sprites:
        offsets += struct.pack("<I", pos)
        pos += 6 + len(data)
        body += struct.pack("<HHH", 6, w, h) + data
    offsets += struct.pack("<I", pos)
    blob = header + bytes(offsets) + bytes(body)
    assert len(blob) == pos, (len(blob), pos)
    return blob


def decode(path):
    data = open(path, "rb").read()
    n = struct.unpack_from("<I", data, 0)[0]
    offs = [struct.unpack_from("<I", data, 4 + 4 * i)[0] for i in range(n + 1)]
    sprites = []
    for i in range(n):
        w, h = struct.unpack_from("<HH", data, offs[i] + 2)
        p = offs[i] + 6
        grid = [[0] * w for _ in range(h)]
        y, x = 0, 0
        while p < offs[i + 1]:
            c = data[p]
            p += 1
            if c < 0x80:
                n2, colors = c, [0] * c
            elif c <= 0xBE:
                n2, colors = 0xBF - c, [data[p]] * (0xBF - c)
                p += 1
            else:
                n2 = 256 - c
                colors = list(data[p:p + n2])
                p += n2
            for color in colors:
                if x >= w or y >= h:
                    break
                grid[y][x] = color
                x += 1
                if x == w:
                    x = 0
                    y += 1
        sprites.append((w, h, grid))
    return sprites


def load_ramp_rgb(trn_path, pal_path):
    """Map every pixel value to the RGB the device will composite.

    This is the engine's own chain (pixel value -> trn -> palette); a synthetic
    ramp would hide shade-direction bugs, which is exactly how a hollow-looking
    CJK build passed an offline check once.
    """
    trn = open(trn_path, "rb").read()
    pal = open(pal_path, "rb").read()
    return [tuple(pal[trn[v] * 3:trn[v] * 3 + 3]) for v in range(256)]


def preview(out_dir, text, sizes, base_dir, trn_path, pal_path):
    """Draw text back out of the atlases, top-down, into a PNG.

    Rows that were not generated are read from ``base_dir`` (the packaged Latin
    atlases), so a mixed line checks both the bottom-up row order and the
    vertical alignment against the engine's own glyphs.
    """
    ramp = load_ramp_rgb(trn_path, pal_path)
    for size in sizes:
        metrics = FONTS[size]
        sprites = {}
        for row in sorted({ord(c) >> 8 for c in text}):
            for directory in (out_dir, base_dir):
                if directory is None:
                    continue
                path = os.path.join(directory, "%d-%02x.clx" % (size, row))
                if os.path.exists(path):
                    sprites[row] = decode(path)
                    break
        line_h = metrics["lineHeight"] + 6
        canvas = Image.new("RGB", (1400, metrics["height"] + 10), (24, 20, 18))
        draw = ImageDraw.Draw(canvas)
        x = 6
        for ch in text:
            if ch == " ":
                x += 8
                continue
            row = ord(ch) >> 8
            if row not in sprites or (ord(ch) & 0xFF) >= len(sprites[row]):
                x += 4
                continue
            w, h, grid = sprites[row][ord(ch) & 0xFF]
            if w == 0:
                x += 4
                continue
            for gy in range(h):
                for gx in range(w):
                    v = grid[gy][gx]
                    if v == 0:
                        continue
                    draw.point((x + gx, 5 + (h - 1 - gy)), fill=ramp[v])
            x += w + 1
        yield size, canvas


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--po", action="append", required=True)
    ap.add_argument("--extra", default="")
    ap.add_argument("--out", required=True)
    ap.add_argument("--ttf", default="/system/fonts/NotoSansCJK-Regular.ttc")
    ap.add_argument("--index", type=int, default=2, help="face index in the collection")
    ap.add_argument("--em", type=float, default=1.30, help="CJK pixels per Latin cap height")
    ap.add_argument("--preview", default="", help="string to render back out for a visual check")
    ap.add_argument("--base", default="",
        help="directory of the packaged Latin atlases, used by --preview for mixed lines")
    ap.add_argument("--fallback", default="",
        help="also write all-blank base pages (<size>-<row>.clx) into this directory")
    ap.add_argument("--gb2312", action="store_true",
        help="bake the 3755 GB2312 level-1 common characters too (hero names, chat input)")
    ap.add_argument("--gb2312-sizes", default="12,22,24,30",
        help="sizes that get the GB2312 set; 42/46 only ever draw translated strings")
    ap.add_argument("--trn", default="", help="colour table for --preview, defaults to <base>/goldui.trn")
    ap.add_argument("--pal", default="",
        help="palette for --preview, defaults to <base>/../ui_art/diablo.pal")
    args = ap.parse_args()

    chars = set(args.extra)
    for po in args.po:
        chars |= charset_from_po(po, args.extra)
    by_row = collections.defaultdict(set)
    for ch in chars:
        if (ord(ch) >> 8) in CJK_ROWS:
            by_row[ord(ch) >> 8].add(ch)
    print("chars %d over %d rows: %s"
          % (sum(len(v) for v in by_row.values()), len(by_row),
             " ".join("%02x" % r for r in sorted(by_row))))

    wide_row = by_row
    wide_sizes = set()
    if args.gb2312:
        wide_sizes = {int(s) for s in args.gb2312_sizes.split(",") if s.strip()}
        wide_row = collections.defaultdict(set, {r: set(v) for r, v in by_row.items()})
        extra = gb2312_level1()
        for ch in extra:
            wide_row[ord(ch) >> 8].add(ch)
        print("gb2312 level-1 adds %d chars, sizes %s -> %d chars over %d rows"
              % (len(extra - chars), sorted(wide_sizes),
                 sum(len(v) for v in wide_row.values()), len(wide_row)))

    probe = ImageFont.truetype(args.ttf, 40, index=args.index)
    print("face:", probe.getname())
    os.makedirs(args.out, exist_ok=True)

    shipped = {}
    total = 0
    count = 0
    for size, metrics in FONTS.items():
        font = ImageFont.truetype(args.ttf, max(8, int(round(metrics["cap"] * args.em))), index=args.index)
        rows_map = wide_row if size in wide_sizes else by_row
        shipped[size] = sorted(rows_map)
        for row in shipped[size]:
            blob = build_row(row, rows_map, metrics, font)
            with open(os.path.join(args.out, "%d-%02x.clx" % (size, row)), "wb") as handle:
                handle.write(blob)
            total += len(blob)
            count += 1
    print("wrote %d files, %d bytes (%.2f MiB) into %s" % (count, total, total / 1048576.0, args.out))

    if args.fallback:
        # FontStack::glyph() answers a blank override slot with (*baseFont)[i]
        # (Source/engine/render/text_render.cpp:71-78). We ship CJK rows only
        # under fonts/<lang>/, so baseFont is an empty optional there: a code
        # point outside the baked set would be undefined behaviour instead of
        # an invisible glyph, and every one of these rows logs two ERROR lines
        # on first use. A blank base page fixes both without touching the engine.
        os.makedirs(args.fallback, exist_ok=True)
        ftotal = 0
        fcount = 0
        for size, metrics in FONTS.items():
            for row in shipped[size]:
                name = os.path.join(args.fallback, "%d-%02x.clx" % (size, row))
                if os.path.exists(name):
                    continue  # a real base page (imported fonts.mpq) wins
                blob = build_row(row, {}, metrics, None)
                with open(name, "wb") as handle:
                    handle.write(blob)
                ftotal += len(blob)
                fcount += 1
        print("wrote %d blank base pages, %d bytes (%.2f MiB) into %s"
              % (fcount, ftotal, ftotal / 1048576.0, args.fallback))

    if args.preview:
        base = args.base or None
        trn = args.trn or (os.path.join(base, "goldui.trn") if base else "")
        pal = args.pal or (os.path.normpath(os.path.join(base, os.pardir, "ui_art", "diablo.pal")) if base else "")
        if not (os.path.exists(trn) and os.path.exists(pal)):
            sys.exit("preview needs --base pointing at the packaged fonts dir "
                     "(goldui.trn and ../ui_art/diablo.pal): %s %s" % (trn, pal))
        for size, canvas in preview(args.out, args.preview, sorted(FONTS), base, trn, pal):
            path = "/tmp/cjk_preview_%d.png" % size
            canvas.save(path)
            print("preview %s" % path)


if __name__ == "__main__":
    main()
