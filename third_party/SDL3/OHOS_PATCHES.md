# 本目录 SDL 源码的改动清单

SDL 的 zlib 许可第 2 条要求「改动过的版本必须 plainly marked as such」。本目录
就是被改动过的 SDL，所以逐条写在这里。

## 来源与基线

- `third_party/SDL3/CMakeLists.txt:8` 声明版本 `3.5.0`（上游没有 `release-3.5.0`
  这个 tag，`codeload.github.com/libsdl-org/SDL` 对 `refs/tags/release-3.5.0`、
  `refs/tags/3.5.0` 都返回 404，即这是一个 main 分支上的开发快照，不是正式发行版，
  所以本项目无法拿它跟某个上游 tag 做逐文件比对）。
- 目录里带一整套 OpenHarmony/HarmonyOS 支持：
  `src/{core,main,misc,filesystem,haptic,video,audio}/openharmony/`、
  `cmake/PreseedOpenHarmonyCache.cmake`（`CMakeLists.txt:75` 引入）、
  `openharmony-project/`（DevEco ArkTS sample）、`CMakeLists.txt:1725-1772` 的
  `elseif(OHOS)` 模块清单，以及 `src/dynapi/SDL_dynapi.sym:1331-1335` 的 5 个
  `SDL_OHOS_*` 导出。这些文件头是 SDL 自己的 zlib 样板
  （`Copyright (C) 1997-2026 Sam Lantinga <slouken@libsdl.org>`），整套后端随
  兄弟工程 PvZPortableH 的鸿蒙 SDL3 快照一起进来（见仓库根 `移植方案.md` §10），
  **不是本项目写的**。
- 版权与许可仍是 zlib：`LICENSE.txt` 原样保留，未删改；打包文本见
  `ohos/Licenses/INDEX.txt` 里的 `sdl3-zlib.txt`。

## fork 自带、本项目未动的部分（先划清边界）

以下符号在**别的鸿蒙工程**里就已经存在，所以不能算本项目的改动。复核方式：

```
llvm-readelf --dyn-syms <兄弟工程>/libSDL3.so | grep -o 'SDL_OHOS_[A-Za-z]*' | sort -u
# PvZPortableH 与 HRenegade 的产物都输出：
#   SDL_OHOS_RequestCursor / SDL_OHOS_RequestSaveTransfer / SDL_OHOS_RequestWindowMode
#   SDL_OHOS_TakeSaveTransferResult / SDL_OHOS_TakeShellWindowMode
```

- `src/core/openharmony/SDL_openharmony.c:105` `cursor_request`、`:1251`
  `SDL_OHOS_RequestWindowMode`、`:1286` `SDL_OHOS_TakeShellWindowMode`、
  `:1300` `SDL_OHOS_RequestCursor`、`:1306` `SDL_JS_ConsumeCursorRequest`、
  `:1314`/`:1342` 存档收发通道；
- `src/core/openharmony/SDL_openharmony.c:1398-1404` 的 NAPI 导出表条目
  （`consumeWindowModeRequest` / `consumeCursorRequest` / `consumeSaveTransferRequest` …）；
- `src/dynapi/SDL_dynapi.sym:1331-1335` 的导出行。

## 本项目追加的 5 处改动

合并上游、或换一份 SDL 快照时，这 5 处要逐条补回。

### 1. `CMakeLists.txt:4345` —— OHOS 不走带版本号的 SONAME

```cmake
elseif(UNIX AND NOT (ANDROID OR CYGWIN OR OHOS))
```

原来的条件命中 OHOS，会给 `libSDL3.so` 加 `VERSION`/`SOVERSION`，于是 `libmain.so`
的 `NEEDED` 写成 `libSDL3.so.0`，而 HAP 里躺着的文件名是 `libSDL3.so`——应用侧动态
加载器按**精确文件名**解析，运行期直接找不到。改完之后的实际产物：

```
llvm-readelf -d entry/libs/arm64-v8a/libmain.so | grep NEEDED
# libz.so / libSDL3.so / libc++_shared.so / libc.so
```

### 2. `src/video/openharmony/SDL_openharmonyevents.c:480` —— 关掉逐事件鼠标日志

`#if 1` → `#if 0`，包住 `:481` 那句 `SDL_Log("MOUSE EVENT! screenX=… ")`。
鼠标一动就是几十行日志，把 `run.log` 刷满，真正有用的引擎日志反而看不见；同文件的
TOUCH EVENT 块上游本来就是 `#if 0`。代价：以后要标定鼠标事件坐标时得临时翻回 `1`。

### 3. `src/video/openharmony/SDL_openharmonymouse.c:32-51` —— 让 `ShowCursor` 真的做事

驱动钩子原本第一行就是 `return false;`（自定义光标整段在 `:52` 起的 `#if 0` 里，
`CreateCursor` / `CreateSystemCursor` / `SetRelativeMouseMode` 全是 `//!!! FIXME`），
而 `src/events/SDL_mouse.c:1995-2020` 的 `SDL_ShowCursor()` **忽略**驱动返回值且恒返
true，所以引擎的隐藏请求既不会报错也不会退避，就这么蒸发了。改法（`:44-45`）：

```c
SDL_OHOS_RequestCursor(visible ? 1 : -1);
SDL_Log("OHOS cursor: game asks for the %s system pointer", visible ? "visible" : "hidden");
```

即除了原来那次 thread-safe 调用，还把意愿写进 fork 自带的握手通道，让 ArkTS 壳轮询
`consumeCursorRequest()` 去施加。之所以必须交给壳：
`pointer.setPointerVisibleSync()` 官方语义是「本进程提出请求，屏幕上的箭头由渲染服务
决定」，它会在 hover/焦点变化时自行把箭头放回来，而 SDL 只在可见性**真的改变**时才调
这个钩子，引擎不会再给第二次机会——壳侧每约 500 ms 重发一次才压得住（见
`entry/src/main/ets/pages/Index.ets` 的「system pointer」小节）。

### 4. `src/core/openharmony/SDL_openharmony.h:47-50` —— 补上声明

fork 只在 `SDL_openharmony.c` 里定义并经 dynapi 导出 `SDL_OHOS_RequestCursor`，
`SDL_openharmony.h` 里没有它，video 后端调不到（本头文件里 `SDL_OHOS_*` 只有这一个声明，
其余 `SDL_OHOS_*` 都是壳经 NAPI / 引擎经 dlsym 用的）。

### 5. `src/core/openharmony/SDL_openharmony.c:813-822` —— 留一行可核对的证据

`CallJSChangeMousePointer()` 里加 `SDL_Log("ArkTS pointer callback ran: %s", …)`（`:820`，
`:819` 保留 fork 原本注释掉的那行）。用来在设备上证明回调真的跑在 JS 线程，而不是
只在 native 侧空转：「日志里有这行」= 通道通了，「没这行」= 参数形状或 TSFN 没起来。

## 另一个第三方库的对照

`third_party/SDL3_mixer` **没有任何改动**：与 `libsdl-org/SDL_mixer` tag
`release-3.2.4` 的 tarball 逐字节比对为 0 处差异（`diff -rq` 无输出）。因此不需要
zlib 第 2 条的「已改动」标注。要注意版本差异：上游 DevilutionX 在
`DevilutionX-ohos/3rdParty/SDL3_mixer/CMakeLists.txt:29-31` pin 的是 `release-3.2.0`，
本项目喂给 CMake 的是 3.2.4 这份源码树（`ohos/build_native.sh:72`）。
