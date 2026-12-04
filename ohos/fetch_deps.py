#!/usr/bin/env python3
"""Mirror DevilutionX's 3rdParty dependencies into a local dist/ directory.

DevilutionX's 3rdParty/*/CMakeLists.txt are wrappers that fetch upstream sources
at configure time through FetchContent_Declare_ExcludeFromAll(). This host can
only reach codeload.github.com (github.com/archive and releases/download both
stall, raw.githubusercontent.com is reset), so every URL is normalised to a
codeload tarball and downloaded once here.

The result is turned into -DFETCHCONTENT_SOURCE_DIR_<NAME>=<dir> arguments by
build_native.sh, which also makes CMake skip the hash checks and the network.

Usage:
    python3 ohos/fetch_deps.py <devilutionx-src> <dist-dir> [name ...]
"""

import json
import os
import re
import subprocess
import sys
import tarfile
import urllib.request

DECLARE_RE = re.compile(
    r"FetchContent_Declare(?:_ExcludeFromAll)?\s*\(\s*(?P<name>\w+)(?P<body>.*?)\n\s*\)",
    re.S,
)
URL_RE = re.compile(r"URL\s+(?P<url>https?://\S+)")
GIT_REPO_RE = re.compile(r"GIT_REPOSITORY\s+(?P<url>\S+)")
GIT_TAG_RE = re.compile(r"GIT_TAG\s+(?P<tag>\S+)")


def normalise(url):
    """Map a GitHub archive/release URL onto codeload."""
    m = re.match(r"https://github\.com/([^/]+)/([^/]+)/archive/(.+?)\.tar\.gz$", url)
    if m:
        owner, repo, ref = m.group(1), m.group(2), m.group(3)
        return "https://codeload.github.com/%s/%s/tar.gz/%s" % (owner, repo, ref)
    m = re.match(r"https://github\.com/([^/]+)/([^/]+)/releases/download/([^/]+)/.*$", url)
    if m:
        owner, repo, tag = m.group(1), m.group(2), m.group(3)
        return "https://codeload.github.com/%s/%s/tar.gz/refs/tags/%s" % (owner, repo, tag)
    m = re.match(r"https://github\.com/([^/]+)/([^/]+?)(?:\.git)?$", url)
    if m:
        return None  # needs a GIT_TAG, handled by the caller
    return url


def declarations(root):
    for name in sorted(os.listdir(os.path.join(root, "3rdParty"))):
        path = os.path.join(root, "3rdParty", name, "CMakeLists.txt")
        if not os.path.isfile(path):
            continue
        text = open(path, encoding="utf-8", errors="ignore").read()
        for block in DECLARE_RE.finditer(text):
            body = block.group("body")
            url = URL_RE.search(body)
            if url:
                yield block.group("name"), normalise(url.group(1))
                continue
            repo, tag = GIT_REPO_RE.search(body), GIT_TAG_RE.search(body)
            if repo and tag:
                base = normalise(repo.group(1).strip('"'))
                if base:
                    yield block.group("name"), "%s/refs/tags/%s" % (base, tag.group(1).strip('"'))


def declarations(root):
    for dname in sorted(os.listdir(os.path.join(root, "3rdParty"))):
        path = os.path.join(root, "3rdParty", dname, "CMakeLists.txt")
        if not os.path.isfile(path):
            continue
        text = open(path, encoding="utf-8", errors="ignore").read()
        # Some wrappers stash the URL in a set(<name>_URL ...) and reference it.
        vars_ = dict(re.findall(r"set\(\s*(\w+_(?:URL|HASH))\s+\"?([^\")\s]+)\"", text))
        for block in DECLARE_RE.finditer(text):
            name, body = block.group("name"), block.group("body")
            url = URL_RE.search(body)
            if not url:
                var = re.search(r"URL\s+\$\{(\w+_URL)\}", body)
                if var and var.group(1) in vars_:
                    url = re.match(r"(https?://\S+)", vars_[var.group(1)])
            if url:
                yield dname, name, normalise(url.group(1).strip("${}"))
                continue
            repo, tag = GIT_REPO_RE.search(body), GIT_TAG_RE.search(body)
            if repo and tag:
                base = repo.group(1).strip('"').removesuffix(".git")
                ref = tag.group(1).strip('"')
                if "github.com" in base:
                    owner_repo = base.split("github.com/")[-1]
                    yield dname, name, "https://codeload.github.com/%s/tar.gz/refs/tags/%s" % (owner_repo, ref)
                else:  # gitlab and friends use the /-/archive/ layout
                    yield dname, name, "%s/-/archive/%s/archive.tar.gz" % (base.rstrip(".git"), ref)


def fetch(url, dest):
    if os.path.exists(dest) and os.path.getsize(dest) > 0:
        print("  cached  %s" % os.path.basename(dest))
        return True
    print("  fetch   %s" % url)
    # curl, not urllib: this host's Python has no CA bundle, so https fails with
    # CERTIFICATE_VERIFY_FAILED while curl negotiates the system store fine.
    rc = subprocess.call(
        ["curl", "-sS", "-L", "--max-time", "900", "-o", dest + ".part", url]
    )
    if rc != 0 or not os.path.exists(dest + ".part") or os.path.getsize(dest + ".part") == 0:
        print("  FAILED  %s (curl rc=%d)" % (url, rc))
        if os.path.exists(dest + ".part"):
            os.remove(dest + ".part")
        return False
    os.replace(dest + ".part", dest)
    return True


def extract(archive, into):
    """Return the single top-level directory the archive contains."""
    with tarfile.open(archive) as tar:
        tops = {n.split("/")[0] for n in tar.getnames() if n}
        safe = [m for m in tar.getmembers() if not (m.name.startswith("/") or ".." in m.name.split("/"))]
        tar.extractall(into, members=safe)
    return sorted(tops)


def main():
    if len(sys.argv) < 3:
        print(__doc__)
        return 2
    root, dist = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
    only = set(sys.argv[3:])
    src_dir = os.path.join(dist, "src")
    os.makedirs(src_dir, exist_ok=True)

    manifest, skipped = {}, []
    want = {o.lower() for o in only}
    for dname, name, url in declarations(root):
        key = name.upper()
        if want and dname.lower() not in want and name.lower() not in want:
            continue
        archive = os.path.join(dist, "%s.tar.gz" % name.lower())
        print("%s:" % name)
        if not fetch(url, archive):
            skipped.append(name)
            continue
        try:
            tops = extract(archive, src_dir)
        except Exception as exc:  # noqa: BLE001
            print("  FAILED  unpack (%s)" % exc)
            skipped.append(name)
            continue
        if len(tops) != 1:
            print("  FAILED  ambiguous top-level dirs: %s" % tops)
            skipped.append(name)
            continue
        manifest["FETCHCONTENT_SOURCE_DIR_" + key] = os.path.join(src_dir, tops[0])
        print("  ok      %s" % manifest["FETCHCONTENT_SOURCE_DIR_" + key])

    with open(os.path.join(dist, "cmake-deps.cmake"), "w", encoding="utf8") as fh:
        fh.write("# Generated by ohos/fetch_deps.py -- local mirrors for every dependency.\n")
        for k, v in sorted(manifest.items()):
            fh.write('set(%s "%s" CACHE PATH "" FORCE)\n' % (k, v))
    with open(os.path.join(dist, "manifest.json"), "w", encoding="utf8") as fh:
        json.dump(manifest, fh, indent=1, sort_keys=True)

    print("\nmirrored %d, skipped %s" % (len(manifest), skipped or "none"))
    print("configure with: -C %s" % os.path.join(dist, "cmake-deps.cmake"))
    return 1 if skipped else 0


if __name__ == "__main__":
    sys.exit(main())
