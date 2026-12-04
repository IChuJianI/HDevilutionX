# 第三方组件与许可 / Third-party notices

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
| DevilutionX | 本构建的引擎源码，以及随包的 assets/ 素材（数据表、宽屏图片、字体图集） | Sustainable Use License 1.0 | Diasurgical 与 DevilutionX 作者 | [licenses/devilutionx-sustainable-use-license.txt](entry/src/main/resources/rawfile/licenses/devilutionx-sustainable-use-license.txt) |
| Noto Sans CJK SC | 界面中文字形点位图集的来源字体 | SIL Open Font License 1.1 | 2014-2021 Adobe；Noto 为 Google Inc. 商标 | [licenses/noto-sans-cjk-sc-sil-ofl-1.1.txt](entry/src/main/resources/rawfile/licenses/noto-sans-cjk-sc-sil-ofl-1.1.txt) |
| SDL 3 | 视频、音频、输入与虚拟文件系统后端（libSDL3.so） | zlib license | Sam Lantinga and contributors | [licenses/sdl3-zlib.txt](entry/src/main/resources/rawfile/licenses/sdl3-zlib.txt) |
| SDL3_mixer | 音频混音与解码（链入 libmain.so） | zlib license | Sam Lantinga and contributors | [licenses/sdl3_mixer-zlib.txt](entry/src/main/resources/rawfile/licenses/sdl3_mixer-zlib.txt) |
| SDL3_image | 图像解码（链入 libmain.so） | zlib license | Sam Lantinga and contributors | [licenses/sdl3_image-zlib.txt](entry/src/main/resources/rawfile/licenses/sdl3_image-zlib.txt) |
| libpng | PNG 解码（SDL3_image 的依赖） | libpng License | The PNG Reference Library Authors | [licenses/libpng-license.txt](entry/src/main/resources/rawfile/licenses/libpng-license.txt) |
| Lua 5.4 | 脚本引擎（链入 libmain.so） | MIT license | Lua.org, PUC-Rio | [licenses/lua-mit.txt](entry/src/main/resources/rawfile/licenses/lua-mit.txt) |
| fmt | 字符串格式化（链入 libmain.so） | MIT license | Victor Zverovich and {fmt} contributors | [licenses/fmt-mit.txt](entry/src/main/resources/rawfile/licenses/fmt-mit.txt) |
| SheenBidi | 双向文本与复杂文字 shaping | Apache License 2.0 | Muhammad Tayyab Akram | [licenses/sheenbidi-apache-2.0.txt](entry/src/main/resources/rawfile/licenses/sheenbidi-apache-2.0.txt) |
| mpqfs | MPQ 游戏档案读取 | MIT license | mpqfs contributors | [licenses/mpqfs-mit.txt](entry/src/main/resources/rawfile/licenses/mpqfs-mit.txt) |
| bzip2 | BZ2 压缩的 MPQ 成员 | bzip2 License | Julian R Seward | [licenses/bzip2-license.txt](entry/src/main/resources/rawfile/licenses/bzip2-license.txt) |
| libsmackerdec | 过场动画（.smk）解码 | GNU LGPL 2.1 or later | Barry Duncan | [licenses/libsmackerdec-lgpl-2.1.txt](entry/src/main/resources/rawfile/licenses/libsmackerdec-lgpl-2.1.txt) |
| sol2 | Lua 与 C++ 的绑定（仅头文件） | MIT license | Rapptz, ThePhD and contributors | [licenses/sol2-mit.txt](entry/src/main/resources/rawfile/licenses/sol2-mit.txt) |
| magic_enum | 枚举反射（仅头文件） | MIT license | Daniil Goncharov | [licenses/magic_enum-mit.txt](entry/src/main/resources/rawfile/licenses/magic_enum-mit.txt) |
| unordered_dense | 哈希表（仅头文件） | MIT license | Martin Leitner-Ankerl | [licenses/unordered-dense-mit.txt](entry/src/main/resources/rawfile/licenses/unordered-dense-mit.txt) |
| PicoSHA2 | SHA-256（仅头文件） | MIT license | okdshin | [licenses/picosha2-mit.txt](entry/src/main/resources/rawfile/licenses/picosha2-mit.txt) |
| tl::expected | 可失败返回值（仅头文件） | CC0 1.0 Universal（公共领域奉献） | Sy Brand | [licenses/tl-expected-cc0.txt](entry/src/main/resources/rawfile/licenses/tl-expected-cc0.txt) |
| dr_mp3 | MP3 解码（SDL3_mixer 内置） | 公有领域或 MIT-0（二选一） | David Reid（mackron） | [licenses/dr_mp3-public-domain-or-mit0.txt](entry/src/main/resources/rawfile/licenses/dr_mp3-public-domain-or-mit0.txt) |
| zlib | 压缩（由系统运行库提供，未打包进 HAP） | zlib license | Jean-loup Gailly and Mark Adler | [licenses/zlib-zlib-license.txt](entry/src/main/resources/rawfile/licenses/zlib-zlib-license.txt) |
| libc++ | C++ 运行库（libc++_shared.so 随包分发） | Apache License 2.0 with LLVM exception | the LLVM Project | [licenses/libcxx-apache-2.0-with-llvm-exception.txt](entry/src/main/resources/rawfile/licenses/libcxx-apache-2.0-with-llvm-exception.txt) |

## 逐项说明

- **DevilutionX**：仅限非商业使用、分发必须免费、副本必须附带条款、修改版必须注明已修改。随包的 assets/txtdata、assets/ui_art、assets/gendata、assets/fonts 取自上游仓库，与源码同许可；它们由上游从原版游戏转录或重绘，原始美术与文字仍归暴雪。
- **Noto Sans CJK SC**：署名逐字取自设备字体 NotoSansCJK-Regular.ttc（index 2）name 表的第 0/7/13/14 项，抄录在 ohos/Licenses/noto-sans-cjk-sc-notice.txt；由该字体烘出 resources/rawfile/assets/fonts/zh_CN/*.clx。中日韩行由引擎分「基础层 + 语言覆盖层」两级加载，故 assets/fonts/ 下另有 492 页空白占位（每页 256 个零宽槽，共 1.2 MB，不含字形数据，玩家自备 fonts.mpq 的真页优先）。原字体不作为文件分发，派生图集仍受 OFL 约束。上游 OFL 文件开头的版权行属于 Charis 字体，没有随本项带入。
- **SDL 3**：本仓库的 third_party/SDL3 是带 OpenHarmony 后端的 SDL 3.5.0 开发快照（上游并无 release-3.5.0 tag），沿自兄弟工程的鸿蒙 SDL fork；本项目又在它之上追加 5 处改动。按 zlib 许可第 2 条「改动版必须注明」，逐条改动（文件、行号、原因、合并上游时要做的事）标在 third_party/SDL3/OHOS_PATCHES.md。
- **SDL3_mixer**：本构建只启用 RAW、WAV 与 MP3（dr_mp3）三个解码器，midi/flac/ogg/opus/mod/wavpack 全部关闭。third_party/SDL3_mixer 是上游 libsdl-org/SDL_mixer tag release-3.2.4 的原样拷贝：424 个文件逐个比对，既无缺少也无多余、内容零差异，因此没有 zlib 第 2 条意义上的改动需要标注。
- **SDL3_image**：仅用于 PNG 资源解码。
- **Lua 5.4**：构建编译的是 `ohos/fetch_deps.py` 按固定标签取回的上游 Lua 5.4.7，其 MIT 正文写在该包内 `include/lua.h` 末尾；本仓库的 `DevilutionX-ohos/3rdParty/Lua/` 只是 CMake 包装、不含许可正文，所以这份文本抄录在 ohos/Licenses 里随仓库分发。
- **libsmackerdec**：静态链入 libmain.so。上游 diasurgical/libsmackerdec@0aaaf8c9 的全部源码（include/ 4 个头、src/ 4 个 cpp）连同 COPYING 已收录进本仓库的 third_party/libsmackerdec/，构建直接编译这一份，替换或重新链接该库的材料齐备，满足 LGPL 2.1 第 6 条对目标码分发的要求。
- **PicoSHA2**：许可正文取自该头文件顶部的注释。
- **tl::expected**：奉献声明取自该头文件顶部的注释。
- **dr_mp3**：双许可文本取自源文件内的 LICENSE 注释块，署名取自同一文件头部与该块内的 「Copyright 2023 David Reid」。
- **zlib**：链接的是设备自带的 libz.so，本应用不重新分发该库。
- **libc++**：Apache 正文取自 SheenBidi 的 LICENSE（与该许可逐字一致），LLVM 例外条款取自 llvm.org/LICENSE.txt 并存于 ohos/Licenses。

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
