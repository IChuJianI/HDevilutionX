#!/usr/bin/env python3
"""Audit the packaged CJK atlases the way the engine reads them.

Answers three questions for ``entry/src/main/resources/rawfile/assets``:

1. Does every shipped override page parse as a CLX sprite list
   (``numSprites == 256``, monotonic absolute offsets, ``offsets[256]`` equal to
   the file size)?  ``ClxToSpriteList`` is what crashes on a bad table.
2. For every character that can reach the screen, does the override slot for
   that size have a non-zero width?  A zero-width slot makes
   ``FontStack::glyph`` fall through to ``(*baseFont)[i]``
   (Source/engine/render/text_render.cpp:71-78), which is the empty-optional
   path the blank base pages only paper over.
3. Are the blank base pages really all-blank, and does a real upstream page
   never get overwritten?

Charset comes from make_cjk_clx.py so the two tools cannot drift apart.

Usage: python3 ohos/tools/audit_cjk_clx.py [--fonts <assets>/fonts]
       [--wide-sizes 12,22,24,30]
"""

import argparse
import collections
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_cjk_clx import CJK_ROWS, FONTS, charset_from_po, gb2312_level1  # noqa: E402

HEADER = 4 + 257 * 4


def parse(path):
    """Return (widths, heights, ok, problems)."""
    data = open(path, "rb").read()
    problems = []
    n = struct.unpack_from("<I", data, 0)[0]
    if n != 256:
        return None, None, False, ["numSprites=%d" % n]
    offs = [struct.unpack_from("<I", data, 4 + 4 * i)[0] for i in range(n + 1)]
    if offs[0] != HEADER:
        problems.append("offsets[0]=%d" % offs[0])
    if any(b <= a for a, b in zip(offs, offs[1:])):
        problems.append("offsets not monotonic")
    if offs[n] != len(data):
        problems.append("offsets[256]=%d size=%d" % (offs[n], len(data)))
    widths, heights = [], []
    for i in range(n):
        # the frame header is 6 bytes: length, then width, then height
        head = struct.unpack_from("<H", data, offs[i])[0]
        if head != 6:
            problems.append("sprite %d headerSize=%d" % (i, head))
        widths.append(struct.unpack_from("<H", data, offs[i] + 2)[0])
        heights.append(struct.unpack_from("<H", data, offs[i] + 4)[0])
    return widths, heights, not problems, problems


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--assets",
        default="entry/src/main/resources/rawfile/assets")
    ap.add_argument("--po", action="append", required=True)
    ap.add_argument("--extra", default="")
    ap.add_argument("--wide-sizes", default="12,22,24,30")
    ap.add_argument("--sample", type=int, default=12,
        help="how many wide-only characters to print for a visual check")
    args = ap.parse_args()

    fonts = os.path.join(args.assets, "fonts")
    wide_sizes = {int(s) for s in args.wide_sizes.split(",") if s.strip()}
    narrow = charset_from_po(args.po[0], args.extra)
    for po in args.po[1:]:
        narrow |= charset_from_po(po, args.extra)
    narrow = {c for c in narrow if (ord(c) >> 8) in CJK_ROWS}
    wide = narrow | {c for c in gb2312_level1() if (ord(c) >> 8) in CJK_ROWS}
    print("charset: translation %d, +gb2312 -> %d (wide sizes %s)"
          % (len(narrow), len(wide), sorted(wide_sizes)))

    bad, blank_base, real_base = [], 0, 0
    ink = collections.Counter()
    for size in sorted(FONTS):
        for row in sorted({ord(c) >> 8 for c in (wide if size in wide_sizes else narrow)}):
            path = os.path.join(fonts, "zh_CN", "%d-%02x.clx" % (size, row))
            if not os.path.exists(path):
                bad.append("%s missing" % path)
                continue
            widths, heights, ok, problems = parse(path)
            if not ok:
                bad.append("%s: %s" % (path, "; ".join(problems)))
                continue
            ink[size] += sum(1 for w in widths if w)
            base = os.path.join(fonts, "%d-%02x.clx" % (size, row))
            if not os.path.exists(base):
                bad.append("no base page for %s" % path)
                continue
            bw, _, bok, bproblems = parse(base)
            if not bok:
                bad.append("base %s: %s" % (base, "; ".join(bproblems)))
            elif max(bw) == 0:
                blank_base += 1
            else:
                real_base += 1

    missed = collections.defaultdict(list)
    for size in sorted(FONTS):
        chars = wide if size in wide_sizes else narrow
        for ch in chars:
            row, slot = ord(ch) >> 8, ord(ch) & 0xFF
            path = os.path.join(fonts, "zh_CN", "%d-%02x.clx" % (size, row))
            if not os.path.exists(path):
                missed[size].append(ch)
                continue
            widths, _, _, _ = parse(path)
            if not widths[slot]:
                missed[size].append(ch)
    print("pages: ink slots per size %s" % dict(sorted(ink.items())))
    print("base pages: %d all-blank, %d with real glyphs" % (blank_base, real_base))
    total = sum(len(v) for v in missed.values())
    print("zero-width (falls through to base): %d" % total)
    for size in sorted(missed):
        chars = wide if size in wide_sizes else narrow
        print("  size %d: %d misses of %d checked%s"
              % (size, len(missed[size]), len(chars),
                 " -> " + "".join(sorted(missed[size])[:20]) if missed[size] else ""))
    only = sorted(wide - narrow)
    print("wide-only sample (must have ink): %s" % "".join(only[:args.sample]))
    print("FAIL: %d" % len(bad) if bad else "PASS: every shipped page is a valid CLX list")
    return 1 if (bad or total) else 0


if __name__ == "__main__":
    sys.exit(main())
