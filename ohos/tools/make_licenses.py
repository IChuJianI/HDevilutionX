#!/usr/bin/env python3
"""Generate the license material for the HarmonyOS build.

Two of the engine's licenses are *conveyance* obligations rather than cosmetic
ones: the Sustainable Use License requires that everyone who receives a copy of
the software also receives a copy of its terms, and the SIL Open Font License
requires the license text to accompany every copy of the (here derived) font
data. Apache-2.0 and LGPL-2.1 add the same requirement for the runtime
libraries that are packaged into the HAP. The in-game 关于与许可 page summarizes
those terms and points at ``resources/rawfile/licenses``, so that directory has
to exist.

Every text is taken verbatim from a file the build actually uses, so the bundle
cannot drift away from what was linked:

  * the dependency sources it compiles (``third_party`` and the tarballs under
    ``dist/src``),
  * the upstream license files under ``DevilutionX-ohos/Packaging/resources``,
  * the license comments shipped inside the vendored header-only libraries.

Only two texts are transcribed instead of copied out of a file the build compiles
in place: Lua's MIT body, which lives at the end of ``lua.h`` inside the tarball
``ohos/fetch_deps.py`` fetches (the ``3rdParty/Lua`` checkout in this repository is
a CMake wrapper without it), and the LLVM exception from llvm.org. Those two live
in ``ohos/Licenses`` with their source recorded there. ``ohos/Licenses``
also holds the Noto notice, which is transcribed from the font on the device: an
OFL notice has to name the font it came from, and the upstream OFL file in this
repository opens with the copyright line of the Charis font instead.

The same table also writes ``THIRD_PARTY_NOTICES.md`` and ``LICENSE.md`` at the
repository root, which keeps the repo notices and the packaged texts in sync.

Usage: python3 ohos/tools/make_licenses.py [--out DIR] [--notices FILE]
"""

import argparse
import glob
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

# One entry per component that is linked into, or derived for, this build.
# ``src`` accepts a plain path, a ``dist/src``-style glob, or one of:
#   @apache            the pure Apache-2.0 body, reused from SheenBidi's LICENSE
#   @body:<file>|<mark>  from <mark> onwards, i.e. the universal license body only
#   @top:<path>        the license comment opening a vendored single header
#   @kw:<path>         the last block comment mentioning LICENSE/ALTERNATIVE
# A glob must match exactly one file; two matches means the text bundled here
# might not be the one that was compiled.
COMPONENTS = [
    dict(name="DevilutionX", out="devilutionx-sustainable-use-license.txt",
         use="本构建的引擎源码，以及随包的 assets/ 素材（数据表、宽屏图片、字体图集）",
         lic="Sustainable Use License 1.0",
         copy="Diasurgical 与 DevilutionX 作者",
         src=["DevilutionX-ohos/LICENSE.md"],
         note="仅限非商业使用、分发必须免费、副本必须附带条款、修改版必须注明已修改。"
              "随包的 assets/txtdata、assets/ui_art、assets/gendata、assets/fonts 取自上游仓库，"
              "与源码同许可；它们由上游从原版游戏转录或重绘，原始美术与文字仍归暴雪。"),
    dict(name="Noto Sans CJK SC", out="noto-sans-cjk-sc-sil-ofl-1.1.txt",
         use="界面中文字形点位图集的来源字体", lic="SIL Open Font License 1.1",
         copy="2014-2021 Adobe；Noto 为 Google Inc. 商标",
         src=["ohos/Licenses/noto-sans-cjk-sc-notice.txt",
              "@body:DevilutionX-ohos/Packaging/resources/LICENSE.OFL.txt|SIL OPEN FONT LICENSE"],
         note="署名逐字取自设备字体 NotoSansCJK-Regular.ttc（index 2）name 表的第 0/7/13/14 "
              "项，抄录在 ohos/Licenses/noto-sans-cjk-sc-notice.txt；由该字体烘出 "
              "resources/rawfile/assets/fonts/zh_CN/*.clx。中日韩行由引擎分「基础层 + 语言覆盖层」"
              "两级加载，故 assets/fonts/ 下另有 492 页空白占位（每页 256 个零宽槽，共 1.2 MB，"
              "不含字形数据，玩家自备 fonts.mpq 的真页优先）。原字体不作为文件分发，派生图集仍受 "
              "OFL 约束。上游 OFL 文件开头的版权行属于 Charis 字体，没有随本项带入。"),
    dict(name="SDL 3", out="sdl3-zlib.txt",
         use="视频、音频、输入与虚拟文件系统后端（libSDL3.so）", lic="zlib license",
         copy="Sam Lantinga and contributors",
         src=["third_party/SDL3/LICENSE.txt"],
         note="本仓库的 third_party/SDL3 是带 OpenHarmony 后端的 SDL 3.5.0 开发快照"
              "（上游并无 release-3.5.0 tag），沿自兄弟工程的鸿蒙 SDL fork；本项目又在它之上"
              "追加 5 处改动。按 zlib 许可第 2 条「改动版必须注明」，逐条改动（文件、行号、原因、"
              "合并上游时要做的事）标在 third_party/SDL3/OHOS_PATCHES.md。"),
    dict(name="SDL3_mixer", out="sdl3_mixer-zlib.txt",
         use="音频混音与解码（链入 libmain.so）", lic="zlib license",
         copy="Sam Lantinga and contributors",
         src=["third_party/SDL3_mixer/LICENSE.txt"],
         note="本构建只启用 RAW、WAV 与 MP3（dr_mp3）三个解码器，midi/flac/ogg/opus/"
              "mod/wavpack 全部关闭。third_party/SDL3_mixer 是上游 libsdl-org/SDL_mixer "
              "tag release-3.2.4 的原样拷贝：424 个文件逐个比对，既无缺少也无多余、内容"
              "零差异，因此没有 zlib 第 2 条意义上的改动需要标注。"),
    dict(name="SDL3_image", out="sdl3_image-zlib.txt",
         use="图像解码（链入 libmain.so）", lic="zlib license",
         copy="Sam Lantinga and contributors",
         src=["dist/src/SDL_image-release-*/LICENSE.txt"],
         note="仅用于 PNG 资源解码。"),
    dict(name="libpng", out="libpng-license.txt",
         use="PNG 解码（SDL3_image 的依赖）", lic="libpng License",
         copy="The PNG Reference Library Authors",
         src=["dist/src/libpng-*/LICENSE"], note=""),
    dict(name="Lua 5.4", out="lua-mit.txt",
         use="脚本引擎（链入 libmain.so）", lic="MIT license",
         copy="Lua.org, PUC-Rio",
         src=["ohos/Licenses/lua-5.4-mit.txt"],
         note="构建编译的是 `ohos/fetch_deps.py` 按固定标签取回的上游 Lua 5.4.7，其 MIT "
              "正文写在该包内 `include/lua.h` 末尾；本仓库的 "
              "`DevilutionX-ohos/3rdParty/Lua/` 只是 CMake 包装、不含许可正文，所以这份文本"
              "抄录在 ohos/Licenses 里随仓库分发。"),
    dict(name="fmt", out="fmt-mit.txt",
         use="字符串格式化（链入 libmain.so）", lic="MIT license",
         copy="Victor Zverovich and {fmt} contributors",
         src=["dist/src/fmt-*/LICENSE"], note=""),
    dict(name="SheenBidi", out="sheenbidi-apache-2.0.txt",
         use="双向文本与复杂文字 shaping", lic="Apache License 2.0",
         copy="Muhammad Tayyab Akram",
         src=["dist/src/SheenBidi-*/LICENSE"], note=""),
    dict(name="mpqfs", out="mpqfs-mit.txt",
         use="MPQ 游戏档案读取", lic="MIT license",
         copy="mpqfs contributors",
         src=["dist/src/mpqfs-*/LICENSE"], note=""),
    dict(name="bzip2", out="bzip2-license.txt",
         use="BZ2 压缩的 MPQ 成员", lic="bzip2 License",
         copy="Julian R Seward",
         src=["dist/src/bzip2-*/LICENSE"], note=""),
    dict(name="libsmackerdec", out="libsmackerdec-lgpl-2.1.txt",
         use="过场动画（.smk）解码", lic="GNU LGPL 2.1 or later",
         copy="Barry Duncan",
         src=["third_party/libsmackerdec/COPYING"],
         note="静态链入 libmain.so。上游 diasurgical/libsmackerdec@0aaaf8c9 的全部源码"
              "（include/ 4 个头、src/ 4 个 cpp）连同 COPYING 已收录进本仓库的 "
              "third_party/libsmackerdec/，构建直接编译这一份，替换或重新链接该库的材料齐备，"
              "满足 LGPL 2.1 第 6 条对目标码分发的要求。"),
    dict(name="sol2", out="sol2-mit.txt",
         use="Lua 与 C++ 的绑定（仅头文件）", lic="MIT license",
         copy="Rapptz, ThePhD and contributors",
         src=["dist/src/sol2-*/LICENSE.txt"], note=""),
    dict(name="magic_enum", out="magic_enum-mit.txt",
         use="枚举反射（仅头文件）", lic="MIT license",
         copy="Daniil Goncharov",
         src=["dist/src/magic_enum-*/LICENSE"], note=""),
    dict(name="unordered_dense", out="unordered-dense-mit.txt",
         use="哈希表（仅头文件）", lic="MIT license",
         copy="Martin Leitner-Ankerl",
         src=["dist/src/unordered_dense-*/LICENSE"], note=""),
    dict(name="PicoSHA2", out="picosha2-mit.txt",
         use="SHA-256（仅头文件）", lic="MIT license",
         copy="okdshin",
         src=["@top:DevilutionX-ohos/3rdParty/PicoSHA2/picosha2.h"],
         note="许可正文取自该头文件顶部的注释。"),
    dict(name="tl::expected", out="tl-expected-cc0.txt",
         use="可失败返回值（仅头文件）", lic="CC0 1.0 Universal（公共领域奉献）",
         copy="Sy Brand",
         src=["@top:DevilutionX-ohos/3rdParty/tl/expected.hpp"],
         note="奉献声明取自该头文件顶部的注释。"),
    dict(name="dr_mp3", out="dr_mp3-public-domain-or-mit0.txt",
         use="MP3 解码（SDL3_mixer 内置）", lic="公有领域或 MIT-0（二选一）",
         copy="David Reid（mackron）",
         src=["@kw:third_party/SDL3_mixer/src/dr_libs/dr_mp3.h"],
         note="双许可文本取自源文件内的 LICENSE 注释块，署名取自同一文件头部与该块内的 "
              "「Copyright 2023 David Reid」。"),
    dict(name="zlib", out="zlib-zlib-license.txt",
         use="压缩（由系统运行库提供，未打包进 HAP）", lic="zlib license",
         copy="Jean-loup Gailly and Mark Adler",
         src=["DevilutionX-ohos/Packaging/resources/LICENSE.zlib.txt"],
         note="链接的是设备自带的 libz.so，本应用不重新分发该库。"),
    dict(name="libc++", out="libcxx-apache-2.0-with-llvm-exception.txt",
         use="C++ 运行库（libc++_shared.so 随包分发）",
         lic="Apache License 2.0 with LLVM exception",
         copy="the LLVM Project",
         src=["@apache", "ohos/Licenses/llvm-exception.txt"],
         note="Apache 正文取自 SheenBidi 的 LICENSE（与该许可逐字一致），LLVM 例外"
              "条款取自 llvm.org/LICENSE.txt 并存于 ohos/Licenses。"),
]

APACHE_SOURCE = "dist/src/SheenBidi-*/LICENSE"

INDEX = """HDevilutionX 随包许可文本 / bundled license texts
================================================

生成方式：`python3 ohos/tools/make_licenses.py`（脚本在本目录的上一级 tools 下）。
本目录里的每一份文本都逐字取自构建实际使用的源文件，因此不会与链入的库脱节；
只有 Lua 的 MIT 文本与 LLVM 例外条款不是从就地编译的文件里直接取出的——Lua 的正文在
`ohos/fetch_deps.py` 取回的上游包内，LLVM 例外条款来自 llvm.org——这两份抄录在
ohos/Licenses，并在文件头记录了来源。

游戏内「关于与许可」页（主菜单 -> 关于与许可）是这些条款的摘要与索引；本目录是
其全文。Sustainable Use License 与 SIL Open Font License 都要求「取得副本的人也
得到条款文本」，Apache-2.0 与 LGPL-2.1 对被打进 HAP 的运行库有同样的要求，所以
这些文本随应用一起分发，而不是只写在仓库里。

组件 -> 文本：

{table}

每份文本的文件头除来源路径外还有一行 Note，说明该组件在本构建里的链接方式；静态链接
的 LGPL 组件（libsmackerdec）其全部源码就在本仓库 third_party/libsmackerdec/，替换或
重新链接该库的材料齐备。Noto 一栏的署名抄自设备字体自身的 name 表，而不是上游仓库里
那份属于 Charis 字体的 OFL 前言。

本应用不重新分发原版游戏的任何文件，游戏数据需由玩家本人提供；随包的 assets/ 素材
（数据表、宽屏图片、字体图集）取自上游 DevilutionX 仓库，与源码同许可，它们所还原的
美术与文字原始版权仍归 Blizzard。Diablo 与 Blizzard Entertainment 是 Blizzard
Entertainment, Inc. 的商标或注册商标，本应用与 Blizzard Entertainment 无关联也未获其
认可。

移植作者：李晨（Li Chen）
本项目地址：github.com/IChuJianI/HDevilutionX

上游作者：Diasurgical 与 DevilutionX 作者
上游项目地址：github.com/diasurgical/devilutionX
"""

NOTICES = """# 第三方组件与许可 / Third-party notices

HDevilutionX 本构建实际链入或派生所用的组件。表内每一项的许可全文都随应用分发，位
于 HAP 内的 `resources/rawfile/licenses/`（仓库路径
`entry/src/main/resources/rawfile/licenses/`）；两份材料由同一条命令生成，不会互相
漂移：

```
python3 ohos/tools/make_licenses.py
```

游戏内「关于与许可」页（主菜单 -> 关于与许可）是这份清单的摘要版，本文件与随包文本
是全文版。上游 DevilutionX 的许可是 **Sustainable Use License 1.0**（不是 GPL），
全文见仓库根目录的 `LICENSE.md`。

| 组件 | 用途 | 许可 | 版权 | 随包文本 |
| --- | --- | --- | --- | --- |
{table}

## 逐项说明

{notes}

## 未包含的组件

引擎的可选依赖在本平台没有构建，因此不在上表内，也不应被说成本应用所用：SDL2、
SDL_audiolib、opus、libvorbis、FLAC、mpg123、discord-game-sdk、libsodium、
googletest，以及上游界面用的 Twemoji 表情图标。上游 `fonts.mpq` 里的 Charis SIL、
New Athena Unicode 与 Unifont 也没有打进本包：中文字形由
`ohos/tools/make_cjk_clx.py` 从设备上的 Noto Sans CJK SC 烘成点位图集，只有派生
图集受 OFL 约束。

## 游戏数据与商标

本应用不重新分发原版游戏的任何文件：包里没有 `diabdat.mpq`、`spawn.mpq`、
`patch_w.mpq`；贴图、语音、音乐、地牢与存档都从玩家本人拥有的游戏副本里读取。

需要如实说明的是，包里带着上游 DevilutionX 仓库与源码一同发布的素材：
`assets/txtdata/`（47 个数据表，含物品、怪物与任务的英文名称）、`assets/ui_art/` 与
`assets/gendata/`（宽屏界面和过场图片）、`assets/fonts/`（上游的位图字体图集）。这些
文件由上游从原版转录或重绘，随源码一起分发、适用下表的 Sustainable Use License；它们
所还原的美术与文字，原始版权仍归 Blizzard。本移植在此之外另外生成了中文字形图集（见
Noto Sans CJK SC 一行）与中文译文。

Diablo - Copyright (c) 1996 Blizzard Entertainment, Inc. All rights reserved.
Diablo 与 Blizzard Entertainment 是 Blizzard Entertainment, Inc. 在美国和/或其他
国家和地区的商标或注册商标。本应用及其维护者与 Blizzard Entertainment 无关联，也未
获得其认可。

## 分发条件

按 Sustainable Use License 1.0：仅限非商业使用；分发必须免费；取得副本的人都应同时
拿到条款文本；修改过的副本必须注明已被修改。本应用满足上述条件——不出售、不捆绑付费
服务、不含广告；构建脚本（`ohos/build_native.sh`、`ohos/fetch_deps.py`、
`ohos/toolchain-ohos.cmake`、`ohos/tools/`）与全部源码同仓库提供，游戏内「关于与许可」
页开头即为本移植的修改声明。需要随附源码的第三方组件也已在仓库内：本项目改动过的 SDL3
在 `third_party/SDL3/`（逐条改动见 `third_party/SDL3/OHOS_PATCHES.md`），未作改动的
SDL3_mixer 与 LGPL 的 libsmackerdec 分别是上游 tag `release-3.2.4`、`0aaaf8c9` 的原样
拷贝。其余依赖（bzip2、fmt、libpng、Lua、magic_enum、mpqfs、SheenBidi、sol2、
SDL3_image、unordered_dense）不随仓库分发，由 `ohos/fetch_deps.py` 按脚本内固定的上游
标签从 codeload.github.com 取回，任何人执行同一条命令得到的是同一批文件。

移植作者：李晨（Li Chen）
本项目地址：github.com/IChuJianI/HDevilutionX

上游作者：Diasurgical 与 DevilutionX 作者
上游项目地址：github.com/diasurgical/devilutionX
"""

ROOT_LICENSE = """# 许可 / License

本仓库的鸿蒙移植部分（`entry/`、`AppScope/`、`ohos/`，以及 `DevilutionX-ohos/` 内为
OpenHarmony 所做的改动）由李晨（Li Chen）编写，并作为 DevilutionX 源码的修改版分发，
因此整体适用下文 Diasurgical 的 Sustainable Use License 1.0 原文。本移植不授予比上游
更宽的权利，也不改变上游许可。

第三方组件的许可、用途与随包文本位置见 `THIRD_PARTY_NOTICES.md`；同一批文本也打进
HAP 的 `resources/rawfile/licenses/`，游戏内「关于与许可」页是其摘要。

本应用不重新分发原版游戏的任何文件，游戏数据需由玩家本人提供。随包的素材
（`assets/` 下的数据表、宽屏图片与字体图集）取自上游 DevilutionX 仓库，与源码同许可；
它们所还原的美术与文字，原始版权仍归 Blizzard。Diablo 与 Blizzard Entertainment 是
Blizzard Entertainment, Inc. 的商标或注册商标，本应用与其无关联也未获认可。

以下逐字收录上游 `DevilutionX-ohos/LICENSE.md`：

---

{body}
"""


def resolve(pattern):
    if not pattern.startswith("dist/src/") and not pattern.startswith("third_party/"):
        return [pattern] if os.path.exists(pattern) else []
    hits = [h for h in sorted(glob.glob(os.path.join(ROOT, pattern))) if os.path.isfile(h)]
    if len(hits) != 1:
        raise SystemExit("error: %s matched %d files, expected exactly 1" % (pattern, len(hits)))
    return hits


def unwrap(comment):
    """Strip C or C++ comment delimiters from a license comment."""
    c = comment.strip()
    if c.startswith("/*"):
        c = c[2:]
        if c.rstrip().endswith("*/"):
            c = c.rstrip()[:-2]
        lines = (line.strip().lstrip("*").strip() for line in c.splitlines())
    else:
        lines = (line.strip().lstrip("/").strip() for line in c.splitlines())
    return "\n".join(lines).strip() + "\n"


def license_body(path, marker):
    """The license text from ``marker`` onwards, dropping any other font's preamble.

    ``@apache`` reuses SheenBidi's file because the Apache body is universal; the
    OFL body is universal the same way, but its preamble names the font, so the
    first lines of the upstream file belong to Charis and must not travel with Noto.
    """
    text = open(path, encoding="utf8", errors="replace").read()
    i = text.find(marker)
    if i < 0:
        raise SystemExit("error: marker %r not found in %s" % (marker, path))
    sep = text.rfind("\n---", 0, i)
    return text[sep + 1:] if sep >= 0 else text[i:]


def top_comment(path):
    """The license comment that opens a vendored single-header library."""
    text = open(path, encoding="utf8", errors="replace").read()
    m = re.match(r"\s*(/\*.*?\*/)|((?:[ \t]*//[^\n]*\n)+)", text, re.S)
    if not m:
        raise SystemExit("error: no comment at the top of %s" % path)
    return unwrap(m.group(1) or m.group(2))


def last_comment_with(path, keywords):
    """The last block comment containing one of ``keywords``.

    ``dr_mp3`` puts its dual-license statement in the middle of the file and
    follows it with an unrelated note, so "last /* */ block" is not enough.
    """
    text = open(path, encoding="utf8", errors="replace").read()
    for block in reversed(re.findall(r"/\*.*?\*/", text, re.S)):
        if any(k.lower() in block.lower() for k in keywords):
            return unwrap(block)
    raise SystemExit("error: no license block matching %s in %s" % (keywords, path))


def chunks_for(component):
    """(text, provenance) pairs making up one component's packaged file."""
    out = []
    for src in component["src"]:
        if src == "@apache":
            path = resolve(APACHE_SOURCE)[0]
        elif src.startswith("@body:"):
            spec = src[len("@body:"):]
            pattern, _, marker = spec.partition("|")
            path = resolve(pattern)[0]
            out.append((license_body(path, marker), path))
            continue
        elif src.startswith("@top:"):
            path = resolve(src[len("@top:"):])[0]
            out.append((top_comment(path), path))
            continue
        elif src.startswith("@kw:"):
            path = resolve(src[len("@kw:"):])[0]
            out.append((last_comment_with(path, ("ALTERNATIVE", "LICENSE")), path))
            continue
        else:
            paths = resolve(src)
            if not paths:
                raise SystemExit("error: missing source %s for %s"
                                 % (src, component["name"]))
            path = paths[0]
        out.append((open(path, encoding="utf8", errors="replace").read(), path))
    return out


def write_if_changed(path, data):
    old = open(path, "rb").read() if os.path.exists(path) else None
    if old != data:
        with open(path, "wb") as handle:
            handle.write(data)
    print("%s %8d  <- %s" % ("wrote" if old != data else "same ",
                             len(data), os.path.relpath(path, ROOT)))


def write_bundle(out_dir):
    os.makedirs(out_dir, exist_ok=True)
    rows = []
    for comp in COMPONENTS:
        parts = chunks_for(comp)
        header = ["HDevilutionX bundled license text",
                  "Component: %s - %s - %s" % (comp["name"], comp["lic"], comp["copy"]),
                  "Taken verbatim from: " + ", ".join(os.path.relpath(p, ROOT)
                                                       for _, p in parts)]
        if comp["note"]:
            header.append("Note: " + comp["note"])
        data = ("\n".join(header) + "\n" + "=" * 64 + "\n\n"
                + "\n\n".join(text.strip() for text, _ in parts) + "\n").encode("utf8")
        write_if_changed(os.path.join(out_dir, comp["out"]), data)
        rows.append("%-44s %s - %s - %s"
                    % (comp["out"], comp["name"], comp["lic"], comp["copy"]))
    write_if_changed(os.path.join(out_dir, "INDEX.txt"),
                     INDEX.replace("{table}", "\n".join(rows)).encode("utf8"))


def write_notices(path):
    licdir = "entry/src/main/resources/rawfile/licenses"
    table = "\n".join("| %s | %s | %s | %s | [licenses/%s](%s/%s) |"
                      % (c["name"], c["use"], c["lic"], c["copy"], c["out"],
                         licdir, c["out"])
                      for c in COMPONENTS)
    notes = "\n".join("- **%s**：%s" % (c["name"], c["note"])
                      for c in COMPONENTS if c["note"])
    write_if_changed(path, NOTICES.replace("{table}", table)
                     .replace("{notes}", notes).encode("utf8"))


def write_root_license(path):
    body = open(os.path.join(ROOT, "DevilutionX-ohos/LICENSE.md"),
                encoding="utf8").read().strip()
    write_if_changed(path, ROOT_LICENSE.replace("{body}", body).encode("utf8"))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=os.path.join(
        ROOT, "entry/src/main/resources/rawfile/licenses"))
    ap.add_argument("--notices", default=os.path.join(ROOT, "THIRD_PARTY_NOTICES.md"))
    ap.add_argument("--license", default=os.path.join(ROOT, "LICENSE.md"))
    args = ap.parse_args()
    write_bundle(args.out)
    write_notices(args.notices)
    write_root_license(args.license)
    total = sum(os.path.getsize(os.path.join(args.out, f)) for f in os.listdir(args.out))
    print("%d texts + INDEX.txt, %d bytes in %s" % (len(COMPONENTS), total, args.out))
    return 0


if __name__ == "__main__":
    sys.exit(main())
