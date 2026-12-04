#!/usr/bin/env python3
"""Compile a gettext .po catalog into the .gmo binary the engine reads.

Upstream builds these with ``msgfmt`` (cmake/Assets.cmake), but Gettext is not
available for the OHOS toolchain host, so the catalog is compiled here instead.
The output layout is the one ``Source/utils/language.cpp`` parses: little endian
magic 0x950412de, no hash table, and entry 0 holding the catalog metadata that
carries ``Plural-Forms``.

Every entry the engine can actually address is verified before writing:
``LanguageTranslate`` packs a value reference as 19 offset bits + 13 length
bits, so a value blob larger than 512 KiB or a single string longer than 8 KiB
would be silently truncated.
"""

import argparse
import ast
import gettext
import io
import struct
import sys


def unquote(line):
    return "".join(ast.literal_eval(part) for part in _string_literals(line))


def _string_literals(text):
    out = []
    i = 0
    while True:
        start = text.find('"', i)
        if start < 0:
            return out
        depth = 0
        end = start + 1
        while end < len(text):
            if text[end] == "\\":
                end += 2
                continue
            if text[end] == '"':
                break
            end += 1
        out.append(text[start:end + 1] + " ")
        i = end + 1


def parse_po(path):
    """Return a list of dicts with id/plural/ctxt/str/flags for every entry."""
    entries = []
    cur = None
    field = None
    pending_flags = []

    def flush():
        nonlocal cur
        if cur is not None and (cur["id"] or cur["str"]):
            entries.append(cur)

    def new_entry():
        nonlocal cur, pending_flags
        cur = {"ctxt": "", "id": "", "plural": "", "str": [], "flags": pending_flags}
        pending_flags = []

    def begin(reuse_ctxt_only):
        # "msgctxt" is always a new entry; "msgid" continues the one that only
        # holds a context so far.
        if cur is None or not (reuse_ctxt_only and cur["ctxt"] and not cur["id"] and not cur["str"]):
            flush()
            new_entry()

    with open(path, encoding="utf-8") as handle:
        for raw in handle:
            line = raw.strip()
            if not line:
                field = None
                continue
            if line.startswith("#"):
                # "#|" is the obsolete previous msgid, "#," the flags, which
                # gettext writes above the msgid they belong to.
                if line.startswith("#,"):
                    pending_flags = [f.strip() for f in line[2:].split(",")]
                field = None
                continue
            if line.startswith("msgctxt"):
                begin(False)
                cur["ctxt"] = unquote(line[len("msgctxt"):])
                field = "ctxt"
                continue
            if line.startswith("msgid_plural"):
                field = "plural"
                cur["plural"] += unquote(line[len("msgid_plural"):])
                continue
            if line.startswith("msgid"):
                begin(True)
                cur["id"] = unquote(line[len("msgid"):])
                field = "id"
                continue
            if line.startswith("msgstr["):
                idx = int(line[line.index("[") + 1:line.index("]")])
                field = "str"
                while len(cur["str"]) <= idx:
                    cur["str"].append("")
                cur["str"][idx] = unquote(line[line.index("]") + 1:])
                continue
            if line.startswith("msgstr"):
                field = "str"
                cur["str"] = [unquote(line[len("msgstr"):])]
                continue
            if line.startswith('"') and cur is not None and field:
                value = unquote(line)
                if field == "id":
                    cur["id"] += value
                elif field == "plural":
                    cur["plural"] += value
                elif field == "ctxt":
                    cur["ctxt"] += value
                elif field == "str":
                    cur["str"][-1] += value
                continue
            field = None
    if cur is not None and (cur["id"] or cur["str"]):
        entries.append(cur)
    return entries


def build(entries, use_fuzzy=False):
    """Return {(msgid_bytes, ...): string} the way msgfmt would emit it."""
    items = []
    skipped_fuzzy = 0
    for e in entries:
        if not e["id"] and not e["str"]:
            continue
        if not e["id"]:
            # The metadata block: always written, it carries Plural-Forms.
            items.append((b"", (e["str"][0] if e["str"] else "").encode("utf-8")))
            continue
        fuzzy = "fuzzy" in e["flags"]
        if fuzzy and not use_fuzzy:
            skipped_fuzzy += 1
            continue
        if e["plural"]:
            forms = [s for s in e["str"]]
            if not any(forms):
                continue
            key = e["id"].encode("utf-8") + b"\x00" + e["plural"].encode("utf-8")
            value = b"\x00".join(f.encode("utf-8") for f in forms)
        else:
            if not e["str"] or not e["str"][0]:
                continue
            key = e["id"].encode("utf-8")
            value = e["str"][0].encode("utf-8")
        if e["ctxt"]:
            key = e["ctxt"].encode("utf-8") + b"\x04" + key
        items.append((key, value))
    # msgfmt emits the metadata entry first with an empty key; sorting puts it there.
    items.sort(key=lambda kv: kv[0])
    return items, skipped_fuzzy


def write_gmo(items, out):
    keys = b""
    vals = b""
    offsets = []
    for key, value in items:
        offsets.append((len(keys), len(key), len(vals), len(value)))
        keys += key + b"\x00"
        vals += value + b"\x00"

    keystart = 7 * 4 + 16 * len(items)
    valuestart = keystart + len(keys)
    table = b""
    for o1, l1, o2, l2 in offsets:
        table += struct.pack("<II", l1, o1 + keystart)
    for o1, l1, o2, l2 in offsets:
        table += struct.pack("<II", l2, o2 + valuestart)

    out.write(struct.pack("<7I", 0x950412de, 0, len(items), 7 * 4,
                          7 * 4 + 8 * len(items), 0, 0))
    out.write(table)
    out.write(keys)
    out.write(vals)
    return keystart, valuestart


def merge(po_files, use_fuzzy):
    """Compile several po files and overlay them, later files winning per msgid.

    The port keeps its own strings in a supplement instead of editing upstream's
    zh_CN.po, so that file stays mergeable.  The metadata entry (empty key) comes
    from the first file only: it carries Plural-Forms and a supplement must not
    replace it.
    """
    meta = None
    merged = {}
    skipped = 0
    for path in po_files:
        items, n = build(parse_po(path), use_fuzzy)
        skipped += n
        for key, value in items:
            if not key:
                if meta is None:
                    meta = value
                continue
            merged[key] = value
    return [(b"", meta)] + sorted(merged.items()), skipped


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("po", nargs="+", help="po files; a later one overrides the same msgid")
    ap.add_argument("gmo")
    ap.add_argument("--use-fuzzy", action="store_true")
    args = ap.parse_args()

    items, skipped = merge(args.po, args.use_fuzzy)
    buf = io.BytesIO()
    keystart, valuestart = write_gmo(items, buf)
    data = buf.getvalue()

    # The engine indexes values with 19 offset bits and lengths with 13.
    largest = max(len(v) for _, v in items)
    total_values = sum(len(v) + 1 for _, v in items)
    if total_values > (1 << 19):
        print("error: value blob is %d bytes, the engine can only address 524288"
              % total_values, file=sys.stderr)
        return 1
    if largest >= (1 << 13):
        print("error: a translation is %d bytes long, the reference size field is 13 bits"
              % largest, file=sys.stderr)
        return 1

    # Round trip with the stdio gettext reader: same format family as the engine's.
    cat = gettext.GNUTranslations(io.BytesIO(data))
    header = cat.info()["plural-forms"] if "plural-forms" in cat.info() else "?"

    with open(args.gmo, "wb") as handle:
        handle.write(data)

    print("%s -> %s: %d entries (%d fuzzy skipped), %d bytes"
          % (" + ".join(args.po), args.gmo, len(items), skipped, len(data)))
    print("  Plural-Forms: %s" % header)
    print("  values blob %d bytes, longest value %d bytes" % (total_values, largest))
    return 0


if __name__ == "__main__":
    sys.exit(main())
