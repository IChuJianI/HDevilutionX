#!/usr/bin/env python3
"""Erase the build machine's project path from the compiled libraries.

DevilutionX's Lua bindings instantiate sol2's ``demangle_type``, which keeps the
compiler's ``__PRETTY_FUNCTION__`` in ``.rodata``. For a namespace-scope lambda
that text is ``... (lambda at <file>:<line>:<col>) ...`` and clang writes the
*invocation path* of the translation unit there. ``-ffile-prefix-map`` (added in
``ohos/toolchain-ohos.cmake``) renames ``__FILE__`` and the debug tables, but on
clang 15 it provably does not touch this one string::

    clang++ -std=gnu++20 -ffile-prefix-map=/tmp/pfmaptest=. /tmp/pfmaptest/a.cpp
    -> [T = ns::(lambda at /tmp/pfmaptest/a.cpp:6:12), seperator_mark = int]

so the absolute build directory would otherwise ship inside ``libmain.so``.

This tool rewrites the prefix in place, byte for byte: the replacement is padded
to the exact original length, so no section moves, no offset changes and every
``string_view`` that was built over the literal keeps its length. What is left
reads as ``/build////.../DevilutionX-ohos/Source/lua/...``, which says nothing
about the machine that produced it.

Run it as the last step of ``ohos/build_native.sh`` (the libraries are copied
into ``entry/libs/arm64-v8a/`` first), or on its own:

    python3 ohos/tools/scrub_build_paths.py            # scrub the installed libs
    python3 ohos/tools/scrub_build_paths.py --check    # verify only, nonzero if dirty
"""

import argparse
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DEFAULT_TARGETS = [os.path.join(ROOT, "entry/libs/arm64-v8a", name)
                   for name in ("libmain.so", "libSDL3.so", "libc++_shared.so")]
# The project directory that follows the machine-specific part of the path.
TAIL = b"DevilutionX-ohos/"
RUN = re.compile(rb"/storage/Users/[^\x00]{0,400}?(?=" + TAIL + rb")", re.S)


def scrub(path, check):
    with open(path, "rb") as fh:
        data = fh.read()
    hits = list(RUN.finditer(data))
    if not hits:
        print("%-28s clean" % os.path.basename(path))
        return 0
    widths = {m.end() - m.start() for m in hits}
    out = bytearray(data)
    for m in hits:
        width = m.end() - m.start()
        head = b"/build"
        filler = head + b"/" * (width - len(head))
        out[m.start():m.end()] = filler
    name = os.path.basename(path)
    if check:
        print("%-28s DIRTY: %d occurrences, widths %s" % (name, len(hits), sorted(widths)))
        return 1
    with open(path, "r+b") as fh:
        fh.seek(0)
        fh.write(out)
        fh.truncate(len(out))
    print("%-28s scrubbed %d occurrences (widths %s, size unchanged)"
          % (name, len(hits), sorted(widths)))
    return 0 if not check else 1


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("targets", nargs="*", default=DEFAULT_TARGETS)
    ap.add_argument("--check", action="store_true", help="report without writing")
    args = ap.parse_args()
    missing = [t for t in args.targets if not os.path.isfile(t)]
    if missing:
        for p in missing:
            print("not found: %s" % p, file=sys.stderr)
        return 2
    return sum(scrub(p, args.check) for p in args.targets)


if __name__ == "__main__":
    sys.exit(main())
