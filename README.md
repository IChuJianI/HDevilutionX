# HDevilutionX

[DevilutionX](https://github.com/diasurgical/devilutionX) 的 HarmonyOS / OpenHarmony 移植，用于运行《暗黑破坏神》（Diablo）。

![HDevilutionX 应用图标](store/icon/hdevilutionx_icon_216.png)

## 功能

- 原版主菜单、地牢、对白与物品栏，界面、键名与游戏正文全中文
- 键盘 + 鼠标：技能热键、按键映射、滚轮缩放、失焦自动暂停、音量跟随
- 2in1 开机即全屏，ESC 只用于游戏菜单，不会退出全屏
- 首次启动导入游戏文件目录，之后直接进入游戏
- 存档可导出/导入到「下载」目录，设置与按键映射写入 ini 并持久化
- 零权限、无网络通路，不收集也不上传任何数据

> 本程序不含任何原版游戏文件（`diabdat.mpq`、`spawn.mpq`、`patch_w.mpq`），需要自备你本人拥有的游戏副本；没有游戏文件时可以用共享版 `spawn.mpq`。触屏操作暂未实现，当前只面向 2in1 键鼠。

| 主菜单 | 设置与键位 | 角色与物品栏 |
| --- | --- | --- |
| ![主菜单](store/promo/pc_01_mainmenu.png) | ![设置与键位](store/promo/pc_02_settings.png) | ![角色与物品栏](store/promo/pc_03_character.png) |

## 下载

[Releases](https://github.com/IChuJianI/HDevilutionX/releases) 里的 `HDevilutionX-<版本>.hap`。这是自行签名的 debug 包，设备上需要先装好你自己的调试证书与 Profile，然后：

```sh
hdc app install HDevilutionX-1.0.0.hap
```

首次启动选择存放 `diabdat.mpq` 的目录即可。也可以用 DevEco Studio 直接 Run。

## 环境

- HarmonyOS 7.0 及以上，`compatibleSdkVersion` 26.0.0，设备类型只有 2in1（电脑），arm64
- DevEco Studio 或 hmos-clt 命令行工具链（`hvigorw`）
- 一份 OHOS NDK，含 `llvm/`、`sysroot/`、`build/cmake/`、`build-tools/cmake`

## 构建

1. 指定 NDK 与签名配置（默认取本机 hmos-clt 的安装位置）：

   ```sh
   export OHOS_NDK_ROOT=/path/to/sdk/default/openharmony/native
   cp build-profile.json5.sample build-profile.json5   # 填入你自己的签名材料
   ```

2. 镜像依赖并编译引擎（582 个目标，产物装到 `entry/libs/arm64-v8a/` 与 `rawfile/assets/`）：

   ```sh
   python3 ohos/fetch_deps.py DevilutionX-ohos dist    # 写 dist/cmake-deps.cmake
   sh ohos/build_native.sh --debug                     # 链接后自动 strip 并擦除构建目录
   ```

3. 中文字形只能在设备上从系统字体烘出（读 `/system/fonts/NotoSansCJK-Regular.ttc` index 2），并铺上引擎两级字体加载所需的空白基础页：

   ```sh
   python3 ohos/tools/make_cjk_clx.py \
       --po DevilutionX-ohos/Translations/zh_CN.po --po ohos/Lang/zh_CN_ohos.po \
       --extra '汉语繁體中文日韩' --gb2312 \
       --out entry/src/main/resources/rawfile/assets/fonts/zh_CN \
       --base entry/src/main/resources/rawfile/assets/fonts \
       --fallback entry/src/main/resources/rawfile/assets/fonts
   ```

4. 编译中文目录（本机没有 `msgfmt`，用自己的编译器）与随包许可文本：

   ```sh
   python3 ohos/tools/po_to_gmo.py DevilutionX-ohos/Translations/zh_CN.po \
       ohos/Lang/zh_CN_ohos.po entry/src/main/resources/rawfile/assets/zh_CN.gmo
   python3 ohos/tools/make_licenses.py
   ```

5. 打包：

   ```sh
   hvigorw clean assembleHap --mode module -p product=default -p module=entry@default -p buildMode=debug
   ```

`build-profile.json5`、`local.properties`、`entry/libs/`、`build-ohos/`、`dist/` 与 `*.hap` 都被 `.gitignore` 排除，避免提交签名口令、证书路径与本机产物。

## 目录

- `AppScope/` — 应用级配置与分层图标
- `entry/` — HarmonyOS 应用（ArkTS 界面、游戏文件导入、随包素材与许可文本）
- `DevilutionX-ohos/` — DevilutionX 引擎源码，含本移植的 OHOS 平台层与九处补丁
- `third_party/` — 随仓库分发的第三方源码：带本项目改动的 SDL3，以及原样拷贝的 SDL3_mixer 与 libsmackerdec
- `ohos/` — 构建脚本、工具链文件、中文文案与许可文本的单源生成器
- `tools/promo/` — 宣传图渲染脚本（源截图不入库）
- `store/` — 仓库页与宣传用的图标、宣传图
- `移植方案.md` — 移植过程的技术记录：平台通道、字体管线、逐项取证

其中 **SDL3** 带为本平台追加的改动（视频、音频、输入、虚拟文件系统通道），逐条列在
[third_party/SDL3/OHOS_PATCHES.md](third_party/SDL3/OHOS_PATCHES.md)；**SDL3_mixer**
是上游 `release-3.2.4` 的原样拷贝，一处未改（与上游 tarball 逐个文件比对，424 个文件零差异）；
**libsmackerdec** 因静态链入而把源码随仓库一起带上，重新链接该库的材料齐备。其余依赖
（bzip2、fmt、libpng、Lua、magic_enum、mpqfs、SheenBidi、sol2、SDL3_image、unordered_dense）
由 `ohos/fetch_deps.py` 按脚本内固定的上游标签取回，不随仓库分发，许可全文仍逐项列在
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。

## 开源许可

引擎源码与本移植整体适用 Diasurgical 的 **Sustainable Use License 1.0**：仅限非商业使用，分发必须免费，取得副本的人必须同时拿到条款文本，修改过的副本必须注明已被修改。条款原文见 [LICENSE.md](LICENSE.md)，本仓库即其对应源代码。本构建实际链入/派生的每个组件，许可全文都随应用分发在 HAP 内的 `resources/rawfile/licenses/`，逐项说明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。游戏内「主菜单 → 关于与许可」是同一批内容的摘要页，并在开头注明本构建改动了 DevilutionX 源码的哪些部分。

| 项目 | 角色 | 许可证 | 地址 |
| --- | --- | --- | --- |
| HDevilutionX | 本项目（HarmonyOS 移植） | Sustainable Use License 1.0 | https://github.com/IChuJianI/HDevilutionX |
| DevilutionX | 游戏引擎 | Sustainable Use License 1.0 | https://github.com/diasurgical/devilutionX |
| SDL3 | 视频/音频/输入（含本项目改动） | zlib | https://github.com/libsdl-org/SDL |
| SDL3_mixer、SDL3_image | 混音与图片解码 | zlib | https://github.com/libsdl-org/SDL_mixer · https://github.com/libsdl-org/SDL_image |
| libsmackerdec | `.smk` 过场解码（静态链入） | LGPL-2.1-or-later | https://github.com/diasurgical/libsmackerdec |
| Lua、sol2、fmt、SheenBidi、mpqfs、bzip2、libpng、magic_enum、unordered_dense、PicoSHA2、tl::expected、dr_mp3、zlib | 引擎依赖 | 见 THIRD_PARTY_NOTICES.md | 逐项列在该文件内 |
| Noto Sans CJK SC | 中文字形图集的生成来源 | SIL Open Font License 1.1 | https://github.com/notofonts/noto-cjk |

## 游戏数据与商标

随包附带上游 DevilutionX 仓库与源码一同发布的素材：`assets/txtdata/`（物品、怪物、任务数据表）、`assets/ui_art/` 与 `assets/gendata/`（宽屏界面与过场图片）、`assets/fonts/`（位图字体图集）。这些由上游转录或重绘、随源码分发并适用上面的许可；它们所还原的美术与文字，原始版权仍归 Blizzard。中文字形图集由设备上的 Noto Sans CJK SC 生成，适用 SIL Open Font License 1.1。

本页的图标、宣传图以及游戏画面截图包含《暗黑破坏神》的美术资源，归 Blizzard Entertainment 所有，仅用于说明界面效果，不属于分发包内容。

Diablo - Copyright (c) 1996 Blizzard Entertainment, Inc. All rights reserved.
Diablo 与 Blizzard Entertainment 是 Blizzard Entertainment, Inc. 在美国和/或其他国家和地区的商标或注册商标。本项目及其维护者与 Blizzard Entertainment 无关联，也未获得其认可。

## 作者

李晨 · 3093376617@qq.com

上游作者：Diasurgical 与 DevilutionX 贡献者。
