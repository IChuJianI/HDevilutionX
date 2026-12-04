<p align="left">
  <img src="AppScope/resources/base/media/foreground.png" width="72" alt="HDevilutionX"/>
</p>

# HDevilutionX

《暗黑破坏神》在 HarmonyOS / OpenHarmony 上的原生客户端，引擎为 DevilutionX。
当前面向 **HarmonyOS PC / 2in1**（arm64），v1.0.0。

本应用**不含任何原版游戏文件**：不含 `diabdat.mpq`、`spawn.mpq`、`patch_w.mpq`，
贴图、语音、音乐、地牢与存档都从你本人拥有的游戏副本里读取。没有游戏文件时可以用
共享版 `spawn.mpq` 玩第一章。

## 现在能用什么

- 主菜单、角色面板、物品栏、地牢正文、对白与提示全中文；界面与键名一并汉化
- 电脑端全屏启动，ESC 只用于游戏菜单，不会退出全屏
- 键盘 + 鼠标：技能热键、滚轮缩放与映射、失焦自动暂停、音量跟随
- 首次启动引导你选择游戏文件目录，之后直接进入游戏
- 存档可导出/导入到「下载」目录，设置与按键映射写入 ini 并持久化
- 触屏操作暂未实现

## 安装

1. 从 Releases 下载 `HDevilutionX-<版本>.hap`
2. 自签名包需要设备上已安装你的调试证书与 Profile；随后
   `hdc app install HDevilutionX-<版本>.hap`（或用 DevEco Studio 直接 Run）
3. 首次启动选择存放 `diabdat.mpq` 的目录

## 从源码构建

前置：一份 OHOS NDK（含 `llvm/`、`sysroot/`、`build/cmake/`、`build-tools/cmake`）。
默认取本机 hmos-clt 的安装位置，其它机器用 `OHOS_NDK_ROOT` 指定：

```sh
export OHOS_NDK_ROOT=/path/to/sdk/default/openharmony/native
cp build-profile.json5.sample build-profile.json5   # 填入你自己的签名材料
```

```sh
python3 ohos/fetch_deps.py DevilutionX-ohos dist     # 依赖镜像，写 dist/cmake-deps.cmake
sh ohos/build_native.sh --debug                      # -> entry/libs/arm64-v8a/ 与 rawfile/assets/
```

中文字形只能在设备上从系统字体烘出（读 `/system/fonts/NotoSansCJK-Regular.ttc`
index 2），并铺上引擎两级字体加载所需的空白基础页：

```sh
python3 ohos/tools/make_cjk_clx.py \
    --po DevilutionX-ohos/Translations/zh_CN.po --po ohos/Lang/zh_CN_ohos.po \
    --extra '汉语繁體中文日韩' --gb2312 \
    --out entry/src/main/resources/rawfile/assets/fonts/zh_CN \
    --base entry/src/main/resources/rawfile/assets/fonts \
    --fallback entry/src/main/resources/rawfile/assets/fonts
```

编译中文目录（本机没有 `msgfmt`，用自己的编译器）与随包许可文本：

```sh
python3 ohos/tools/po_to_gmo.py DevilutionX-ohos/Translations/zh_CN.po \
    ohos/Lang/zh_CN_ohos.po entry/src/main/resources/rawfile/assets/zh_CN.gmo
python3 ohos/tools/make_licenses.py
```

最后打包：

```sh
hvigorw clean assembleHap buildMode=debug
```

`third_party/` 里是本项目实际编译的第三方源码。其中 **SDL3** 带为本平台追加的改动
（视频、音频、输入、虚拟文件系统通道），逐条列在
[third_party/SDL3/OHOS_PATCHES.md](third_party/SDL3/OHOS_PATCHES.md)；
**SDL3_mixer** 是上游 `release-3.2.4` 的原样拷贝，一处未改（与上游 tarball
`diff -rq` 零差异）；**libsmackerdec** 因静态链入而把源码随仓库一起带上，同样列在
该文档之外的 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) 里说明。

## 许可

- 引擎源码与本移植整体适用 Diasurgical 的 **Sustainable Use License 1.0**：仅限非
  商业使用，分发必须免费，取得副本的人必须同时拿到条款文本，修改过的副本必须注明
  已被修改。条款原文见 [LICENSE.md](LICENSE.md)。
- 本构建实际链入/派生的每个组件，其许可全文都随应用分发，位置与逐项说明见
  [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)；同一批文本也在 HAP 内的
  `resources/rawfile/licenses/`。
- 游戏内「关于与许可」页（主菜单 → 关于与许可）是上述内容的摘要，并在开头注明本
  构建对 DevilutionX 源码做了哪些修改。

## 游戏数据与商标

随包附带上游 DevilutionX 仓库与源码一同发布的素材：`assets/txtdata/`（物品、怪物、
任务数据表）、`assets/ui_art/` 与 `assets/gendata/`（宽屏界面与过场图片）、
`assets/fonts/`（位图字体图集）。这些由上游转录或重绘、随源码分发并适用上面的许可；
它们所还原的美术与文字，原始版权仍归 Blizzard。中文字形图集由设备上的
Noto Sans CJK SC 生成，适用 SIL Open Font License 1.1。

Diablo - Copyright (c) 1996 Blizzard Entertainment, Inc. All rights reserved.
Diablo 与 Blizzard Entertainment 是 Blizzard Entertainment, Inc. 在美国和/或其他国家
和地区的商标或注册商标。本项目及其维护者与 Blizzard Entertainment 无关联，也未获得其
认可。

## 作者

移植作者：李晨
本项目：github.com/IChuJianI/HDevilutionX

上游作者：Diasurgical 与 DevilutionX 贡献者
上游项目：github.com/diasurgical/devilutionX
