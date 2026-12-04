import { fileIo, fileUri, ListFileOptions, picker } from '@kit.CoreFileKit';
import { bundleManager } from '@kit.AbilityKit';
import { BusinessError, zlib } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { pointer } from '@kit.InputKit';
import { display, window } from '@kit.ArkUI';
import sdl from 'libSDL3.so';

import { LogPanel } from '../components/LogPanel';
import { append_log, ENGINE_DIR_NAME } from '../utils/AppLog';

const DOMAIN = 0x0000;
const TAG = 'HDX/DATA';
const PICKER_START_URI = 'file://docs/storage/Users/currentUser/Download';

// The engine's save/config/pref directory. SDL_GetPrefPath("diasurgical",
// "devilution") on OpenHarmony resolves to "<application filesDir>/devilution/"
// (src/filesystem/openharmony/SDL_sysfilesystem.c ignores the org and uses only
// the app name), so importing the archives there is enough for
// GetMPQSearchPaths() to find them; saves, diablo.ini and run.log go there too.
const GAME_DIR_NAME: string = ENGINE_DIR_NAME;
// One of these has to exist before the engine will get past its CD check.
const MAIN_MPQS: string[] = ['diabdat.mpq', 'spawn.mpq'];
// Optional Hellfire additions, looked up by exactly these lowercase names.
const EXTRA_MPQS: string[] = ['hellfire.mpq', 'hfmonk.mpq', 'hfmusic.mpq',
  'hfbarb.mpq', 'hfbard.mpq', 'hfvoice.mpq'];
// Importing is synchronous, so the UI gets a repaint chance every N files.
const PROGRESS_EVERY: number = 4;
// Release builds keep this false: a debug button floating over the game does not
// look finished and ends up in the store screenshots. The engine log, the crash
// record and the UI log are still written under filesDir — flip it back to true
// only while diagnosing on a bench build.
const SHOW_LOG_PANEL: boolean = false;
// How deep below the chosen folder to look for archives.
const MAX_SEARCH_DEPTH: number = 3;
// One loop drives all of the shell-side channels (system pointer, save transfer)
// because each of them is a polled atomic on the SDL side. The system arrow can be
// restored by the render service on its own (focus and hover changes), so the
// pointer state is re-asserted from a loop rather than trusted after one call.
const SHELL_POLL_MS: number = 100;
// Only every Nth tick re-sends the pointer state; the loop is a safety net, not a
// poll of the multimodal service.
const CURSOR_REASSERT_TICKS: number = 5;
// Full screen is kept the way HRA20K keeps it: the ability declares that it supports full
// screen only, both in module.json5 and at runtime, so the window manager never has a
// floating state for Escape's "leave immersive" shortcut to fall back to. Escape therefore
// stays a plain key that reaches the engine, and the shell has nothing to chase afterwards.
const WINDOW_LOCK_RETRY: number = 6;
const WINDOW_LOCK_RETRY_MS: number = 300;
// A backup is one hero archive per character plus the settings file. The imported
// game archives also live in this folder, and they are the install rather than the
// player's progress, so they stay out of the zip (hundreds of MB).
const SAVE_SUFFIX: string = '.sv';
const INI_NAME: string = 'diablo.ini';
// Recognised name of the save folder inside an archive, so a hand-made zip works.
const SAVE_ROOT_NAME: string = 'userdata';
// The saves being replaced are moved here first and deleted on success, so a failure
// halfway through cannot leave the player with a mixed set. Sibling of the game
// directory, never inside it: the engine lists that folder and would see the backup.
const SAVE_IMPORT_BACKUP_SUFFIX: string = '.svbak';

function describe_error(e: Object): string {
  const err = e as BusinessError;
  return err.code !== undefined ? '[' + err.code + '] ' + err.message : String(e);
}

// A discovered archive: where it is and the name the engine will look for.
class ArchiveEntry {
  uri: string;
  path: string;
  name: string;

  constructor(uri: string, path: string, name: string) {
    this.uri = uri;
    this.path = path;
    this.name = name;
  }
}

// What the window manager still keeps for the status bar and the dock over this window.
// `known` is false when the device refuses to report it, which is its own answer: a
// presentation cannot be judged as covering the screen then.
class ScreenOwnership {
  top: number;
  bottom: number;
  drawn: boolean;
  known: boolean;

  constructor(top: number, bottom: number, drawn: boolean, known: boolean) {
    this.top = top;
    this.bottom = bottom;
    this.drawn = drawn;
    this.known = known;
  }
}

@Component
struct GameView {
  // The pointer leaving the game surface (log panel, window chrome) is where the
  // system arrow has to come back, so the shell needs to hear about it.
  onHoverChange: (isHover: boolean) => void = () => {
  };
  onFocusChange: (isFocused: boolean) => void = () => {
  };
  onKeyPress: (code: number, isDown: boolean) => void = () => {
  };

  build() {
    // The XComponent's library name loads libSDL3.so, whose surface callback is
    // what starts the engine. Apart from that the shell only keeps the system
    // pointer out of the game's way while the surface is hovered.
    //
    // SDL reads the keyboard through OH_NativeXComponent_RegisterKeyEventCallback,
    // and that callback only fires while this component holds focus: a surface that
    // is merely visible gets mouse events (those come from the hover/touch
    // registration) but no keys. So it declares itself a focus target and takes the
    // page's initial focus. onKeyEvent is a listener only, returning false keeps
    // propagation, and it exists to tell the two failure modes apart in the log.
    // Escape is deliberately not claimed anywhere: the window has no floating mode to
    // fall back to, so the system shortcut is inert and the key reaches the game as the
    // plain menu key it is.
    XComponent({ id: 'SDL_XComponent', type: XComponentType.SURFACE, libraryname: 'SDL3' })
      .width('100%')
      .height('100%')
      .focusable(true)
      .defaultFocus(true)
      .onFocus(() => {
        this.onFocusChange(true);
      })
      .onBlur(() => {
        this.onFocusChange(false);
      })
      .onKeyEvent((event: KeyEvent) => {
        this.onKeyPress(event.keyCode, event.type === KeyType.Down);
        return false;
      })
      .onHover((isHover: boolean) => {
        this.onHoverChange(isHover);
      })
  }
}

@Entry
@Component
struct Index {
  // True once the game directory holds a main archive; the XComponent waits for
  // it because the engine quits instead of waiting for the player.
  @State private dataReady: boolean = false;
  // Set as soon as the archives are found, from the page's own first pass: the XComponent
  // is what launches the engine, so there is no start screen between the two.
  @State private starting: boolean = false;
  @State private busy: boolean = false;
  @State private status: string = '';
  // Log-only: no view renders it any more, so it must not drive re-renders.
  private found: string[] = [];

  private filesDir: string = '';
  private cacheDir: string = '';
  private gameDir: string = '';

  // The picker, the zip and the file swapping all run here, so the engine's request
  // is only ever handled one at a time.
  private saveTransferBusy: boolean = false;

  // ---- system pointer ----
  // DevilutionX draws its own hand, so on a 2in1 window the player sees two
  // cursors unless the shell takes the system arrow away. SDL's own hook only
  // fires once per change and the render service brings the arrow back on hover
  // and focus transitions, so the shell owns the state and repeats it.
  private mainWindow: window.Window | undefined = undefined;
  private windowId: number = -1;
  private pollTimer: number = -1;
  // Key events are logged until this budget runs out: a held key repeats at
  // ~30/s and run.log is meant to stay readable.
  private keyTraceLeft: number = 40;
  private tick: number = 0;
  private gameHovered: boolean = true;
  // Only telemetry now: whether the engine last asked for the arrow to be shown.
  // The shell decides by geometry, so the wish is logged but not acted on.
  private engineCursorVisible: boolean = false;
  private appliedHidden: boolean = false;
  // The pointer APIs are retried on every beat, so a refusal is only worth one
  // line in the log until something changes.
  private pointerErrorLogged: boolean = false;

  // ---- full-screen lock ----
  // Escape is the window manager's own shortcut for leaving full screen, and the SDK exposes no
  // switch for it. HRA20K's answer is declarative: an ability that supports no other window mode
  // has nothing to fall back to, so the shortcut is inert. The shell repeats that declaration at
  // runtime and keeps only a status listener as the last resort.
  private statusListener: ((status: window.WindowStatusType) => void) | undefined = undefined;
  // Counted for the log: a repair should never happen once the mode declaration lands.
  private fullScreenRepairs: number = 0;
  // The main window is not always reachable on the first beat of the page.
  private windowLockRetriesLeft: number = WINDOW_LOCK_RETRY;
  // Screen size in pixels, the same unit the window rect is reported in. Only used to say in
  // the log whether the game really has the whole screen.
  private displayW: number = 0;
  private displayH: number = 0;

  aboutToAppear(): void {
    const context = this.getUIContext().getHostContext();
    if (context !== undefined) {
      // Application-level dir, not this module's: it is what SDL reports as the
      // writable root and therefore where the engine looks for its archives.
      const app = context.getApplicationContext();
      this.filesDir = app.filesDir;
      this.cacheDir = app.cacheDir;
      this.gameDir = app.filesDir + '/' + GAME_DIR_NAME;
      this.ensureDir(this.gameDir);
    }
    this.scan();
    append_log(this.filesDir, 'startup', this.dataReady
      ? 'game archives present: ' + this.found.join(', ')
      : 'no game archives in ' + this.gameDir);
    // From the first screen onwards, not only once the engine starts: the import page
    // belongs to the game too, and the mode declaration is what makes Escape inert.
    this.lockFullScreen('launch');
    // A previous run already imported the archives, so this is the normal boot: the engine
    // launches with the first screen instead of waiting for a start button.
    if (this.dataReady) {
      this.launchEngine('auto');
    }
  }

  // Re-reads the import target so a failed copy still shows what landed.
  private scan(): void {
    const found: string[] = [];
    for (const name of this.listNames(this.gameDir)) {
      const lower = name.toLowerCase();
      if (MAIN_MPQS.indexOf(lower) >= 0 || EXTRA_MPQS.indexOf(lower) >= 0) {
        if (this.isFile(this.joinPath(this.gameDir, lower))) {
          found.push(lower);
        }
      }
    }
    this.found = found;
    for (const name of found) {
      if (MAIN_MPQS.indexOf(name) >= 0) {
        this.dataReady = true;
        return;
      }
    }
    this.dataReady = false;
  }

  // ---- document picker ----

  private async pickFolder(): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (context === undefined) {
      return;
    }
    try {
      const options = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 1;
      options.selectMode = picker.DocumentSelectMode.FOLDER;
      options.defaultFilePathUri = PICKER_START_URI;
      const documentPicker = new picker.DocumentViewPicker(context);
      const uris = await documentPicker.select(options);
      if (uris.length > 0) {
        await this.importFolder(uris[0]);
      }
    } catch (e) {
      this.reportError('选择文件夹', e);
    }
  }

  // Imports every archive under the chosen folder, which is usually either the
  // game install directory or a "Diablo" folder holding the CD dump.
  private async importFolder(uri: string): Promise<void> {
    this.busy = true;
    let stage = '读取所选文件夹';
    try {
      this.status = '正在读取所选文件夹…';
      const folderPath = this.listableFolderPath(this.folderPathOf(uri));
      stage = '查找游戏文件';
      const archives = this.findArchives(uri, folderPath, 0);
      if (archives.length === 0) {
        throw new Error('所选文件夹内未找到 .mpq 游戏文件');
      }
      stage = '复制游戏文件';
      this.status = '正在复制 ' + archives.length.toString() + ' 个游戏文件…';
      let copied = 0;
      let bytes = 0;
      for (const entry of archives) {
        const dst = this.joinPath(this.gameDir, entry.name);
        this.copyGrantedFile(entry.uri, entry.path, dst);
        copied += 1;
        bytes += this.fileSize(dst);
        if (copied % PROGRESS_EVERY === 0) {
          this.status = '已复制 ' + copied.toString() + '/' + archives.length.toString() + ' 个文件';
          await this.delay(0);
        }
      }
      this.status = '';
      append_log(this.filesDir, 'import', 'copied ' + copied.toString() + ' archives, '
        + this.megabytes(bytes) + ' MB total');
      this.toast('已导入 ' + copied.toString() + ' 个游戏文件');
    } catch (e) {
      this.reportError(stage, e);
    } finally {
      this.busy = false;
      this.scan();
      // First run ends here too: the game opens as soon as the archives are in place.
      if (this.dataReady) {
        this.launchEngine('imported');
      }
    }
  }

  // ---- archive discovery ----

  private findArchives(uri: string, path: string, depth: number): ArchiveEntry[] {
    const found: ArchiveEntry[] = [];
    let names: string[] = [];
    try {
      names = this.listFolder(uri, path);
    } catch (e) {
      return found;
    }
    for (const name of names) {
      if (name.length === 0 || name.startsWith('.')) {
        continue;
      }
      const childUri = this.joinPath(uri, name);
      const childPath = path.length > 0 ? this.joinPath(path, name) : '';
      const base = childPath.length > 0 ? childPath : childUri;
      if (this.isDir(base)) {
        if (depth + 1 <= MAX_SEARCH_DEPTH) {
          const nested = this.findArchives(childUri, childPath, depth + 1);
          for (const entry of nested) {
            found.push(entry);
          }
        }
        continue;
      }
      const wanted = this.wantedName(name);
      if (wanted.length > 0) {
        found.push(new ArchiveEntry(childUri, childPath, wanted));
      }
    }
    return found;
  }

  // The engine asks for these names verbatim (Source/engine/assets.cpp), and on
  // a case-sensitive filesystem only the lowercase spelling of the Hellfire
  // archives matches, so every imported file is stored under the lowercased name
  // the game will look for; scan() compares against the same lowercase list.
  private wantedName(fileName: string): string {
    const lower = fileName.toLowerCase();
    if (!lower.endsWith('.mpq')) {
      return '';
    }
    if (MAIN_MPQS.indexOf(lower) >= 0 || EXTRA_MPQS.indexOf(lower) >= 0) {
      return lower;
    }
    return '';
  }

  // ---- small filesystem helpers ----

  private exists(path: string): boolean {
    try {
      return fileIo.accessSync(path);
    } catch (e) {
      return false;
    }
  }

  private isDir(target: string): boolean {
    try {
      return fileIo.statSync(target).isDirectory();
    } catch (e) {
      return false;
    }
  }

  private isFile(target: string): boolean {
    try {
      return fileIo.statSync(target).isFile();
    } catch (e) {
      return false;
    }
  }

  private fileSize(path: string): number {
    try {
      return fileIo.statSync(path).size;
    } catch (e) {
      return 0;
    }
  }

  private joinPath(folder: string, name: string): string {
    return folder.endsWith('/') ? folder + name : folder + '/' + name;
  }

  // mkdirSync throws 13900015 even with recursion when the leaf exists already.
  private ensureDir(path: string): void {
    if (!this.isDir(path)) {
      try {
        fileIo.mkdirSync(path, true);
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'cannot create %{public}s', path);
      }
    }
  }

  // listFileSync only understands the plain path part of a picker folder URI.
  private folderPathOf(folderUri: string): string {
    try {
      return new fileUri.FileUri(folderUri).path;
    } catch (e) {
      return '';
    }
  }

  private listNames(folder: string): string[] {
    const options: ListFileOptions = { recursion: false };
    return fileIo.listFileSync(folder, options);
  }

  // The URI path is percent-encoded for non-ASCII folder names; probe both
  // forms and keep whichever the filesystem layer can actually list.
  private listableFolderPath(path: string): string {
    const candidates: string[] = [];
    if (path.length > 0) {
      candidates.push(path);
      try {
        const decoded = decodeURIComponent(path);
        if (decoded !== path) {
          candidates.push(decoded);
        }
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'failed to decode folder path');
      }
    }
    for (const candidate of candidates) {
      try {
        this.listNames(candidate);
        return candidate;
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'cannot list folder path');
      }
    }
    return path;
  }

  private listFolder(uri: string, path: string): string[] {
    let firstError: Error | undefined = undefined;
    if (path.length > 0) {
      try {
        return this.listNames(path);
      } catch (e) {
        firstError = e as Error;
      }
    }
    try {
      return this.listNames(uri);
    } catch (e) {
      throw firstError !== undefined ? firstError : (e as Error);
    }
  }

  // Reads through the granted child URI first; the plain path is the fallback.
  private copyGrantedFile(srcUri: string, srcPath: string, dst: string): void {
    let src: fileIo.File | undefined = undefined;
    let firstError: Error | undefined = undefined;
    if (srcUri.startsWith('file://')) {
      try {
        src = fileIo.openSync(srcUri, fileIo.OpenMode.READ_ONLY);
      } catch (e) {
        firstError = e as Error;
      }
    }
    if (src === undefined && srcPath.length > 0) {
      try {
        src = fileIo.openSync(srcPath, fileIo.OpenMode.READ_ONLY);
      } catch (e) {
        if (firstError === undefined) {
          firstError = e as Error;
        }
      }
    }
    if (src === undefined) {
      throw firstError !== undefined ? firstError : new Error('无法读取 ' + srcUri);
    }
    try {
      fileIo.copyFileSync(src.fd, dst);
    } finally {
      fileIo.closeSync(src);
    }
  }

  // ---- presentation ----

  private delay(ms: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => {
      setTimeout(resolve, ms);
    });
  }

  private megabytes(bytes: number): string {
    return Math.round(bytes / (1024 * 1024)).toString();
  }

  private toast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message });
  }

  private reportError(stage: string, e: Object): void {
    const err = e as BusinessError;
    const code = err.code !== undefined ? '[' + err.code + '] ' : '';
    const message = err.message !== undefined ? err.message : String(e);
    hilog.error(DOMAIN, TAG, 'import failed (%{public}s): %{public}s%{public}s', stage, code, message);
    append_log(this.filesDir, 'import', 'failed (' + stage + '): ' + code + message);
    this.status = '导入失败（' + stage + '）：' + code + message;
  }

  private launchEngine(reason: string): void {
    if (this.starting) {
      return;
    }
    append_log(this.filesDir, 'startup', 'engine launched (' + reason + '), archives: ' + this.found.join(', '));
    this.starting = true;
    this.startShellPoll();
    this.lockFullScreen(reason);
    // The surface does not exist until this build pass runs, so focus is asked for
    // after it rather than from here.
    setTimeout(() => {
      this.focusGameSurface(1);
    }, 300);
    // Unlike HRA20K, this engine asks for full screen itself a moment after the surface exists,
    // and that request re-derives the window state. Re-asserting once it has settled keeps the
    // mode declaration and the disabled hot zones on top of the engine's own answer.
    setTimeout(() => {
      this.lockFullScreen('engine settled');
    }, 2600);
  }

  // ---- shell poll loop ----

  private startShellPoll(): void {
    if (this.pollTimer !== -1) {
      return;
    }
    this.pollTimer = setInterval(() => {
      this.pollCursor();
      this.pollSaveTransfer();
    }, SHELL_POLL_MS);
  }

  private stopShellPoll(): void {
    if (this.pollTimer !== -1) {
      clearInterval(this.pollTimer);
      this.pollTimer = -1;
    }
  }

  aboutToDisappear(): void {
    this.stopShellPoll();
    this.stopWatchingWindow();
    // The hidden arrow is a process-wide setting, so hand it back in case this
    // page is torn down while the app lives on. setSystemCursor never rejects.
    this.setSystemCursor(true);
  }

  // SDL creates the window itself, so it may not be enumerable on the first
  // tick; the poll loop keeps trying until setPointerStyle has an id to work with.
  private async ensureMainWindow(): Promise<void> {
    if (this.mainWindow !== undefined) {
      return;
    }
    const context = this.getUIContext().getHostContext();
    if (context === undefined) {
      return;
    }
    try {
      this.mainWindow = await window.getLastWindow(context);
      this.windowId = this.mainWindow.getWindowProperties().id;
      append_log(this.filesDir, 'pointer', 'main window id is ' + this.windowId.toString());
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'getLastWindow failed: %{public}s', describe_error(e));
    }
  }

  // HRA20K's answer to Escape, copied: the window manager offers the "leave immersive" shortcut
  // and the edge hot zones only to a window that has a floating state to fall back to. So the
  // ability declares full screen as its only window mode — module.json5 plus lockFullScreenOnly
  // below — and is maximized with both hot zones switched off. Escape then has nothing to do to the
  // window and reaches the engine as the plain menu key, which is why the shell no longer claims
  // the key, watches the window geometry or repairs an exit; the status listener is only a last
  // resort that says out loud in the log if this device ever does offer a floating state.
  private async lockFullScreen(origin: string): Promise<void> {
    await this.ensureMainWindow();
    const win = this.mainWindow;
    if (win === undefined) {
      // SDL owns the window creation, so the main window is not always enumerable on the page's
      // first beat. A few retries are worth it: the declaration only goes to work once it lands.
      if (this.windowLockRetriesLeft > 0) {
        this.windowLockRetriesLeft--;
        setTimeout(() => {
          this.lockFullScreen(origin);
        }, WINDOW_LOCK_RETRY_MS);
      } else {
        append_log(this.filesDir, 'window', 'full screen: no main window to configure');
      }
      return;
    }
    this.readDisplaySize();
    this.lockFullScreenOnly(win);
    await this.enterFullScreen(win, origin);
    this.watchWindowStatus(win);
  }

  // The manifest declares the same list; repeating it at runtime keeps a window manager that reads
  // the manifest loosely from ever offering a floating state for this ability.
  private lockFullScreenOnly(win: window.Window): void {
    this.tryWindow('full screen mode locked',
      (): Promise<void> => win.setSupportedWindowModes([bundleManager.SupportWindowMode.FULL_SCREEN]));
  }

  // The immersive presentation is the one whose documentation switches both hot zones off while the
  // player drags, and the explicit call afterwards covers the transitions that would bring the bars
  // back on their own. The last call wins between the two, so both say the same thing.
  private async enterFullScreen(win: window.Window, origin: string): Promise<void> {
    const maximized = await this.tryWindow('maximized immersive',
      (): Promise<void> =>
        win.maximize(window.MaximizePresentation.ENTER_IMMERSIVE_DISABLE_TITLE_AND_DOCK_HOVER));
    if (!maximized) {
      return;
    }
    await this.tryWindow('hot zones off', (): Promise<void> => win.setTitleAndDockHoverShown(false, false));
    append_log(this.filesDir, 'window', 'full screen (' + origin + '): ' + this.readFullscreen(win)
      + ', display ' + this.displayLabel());
  }

  // A window that supports no other mode has no reason to report FLOATING. If it ever does, the
  // presentation is asked for again rather than reasoned about; the count is logged because the
  // expected value once the lock holds is zero.
  private watchWindowStatus(win: window.Window): void {
    if (this.statusListener !== undefined) {
      return;
    }
    const listener = (status: window.WindowStatusType): void => {
      append_log(this.filesDir, 'window', 'window status event: ' + status.toString());
      if (status === window.WindowStatusType.FLOATING) {
        this.fullScreenRepairs++;
        append_log(this.filesDir, 'window', 'window left full screen, repair '
          + this.fullScreenRepairs.toString());
        this.enterFullScreen(win, 'repair');
      }
    };
    this.statusListener = listener;
    this.windowCall('status events subscribed', (): void => {
      win.on('windowStatusChange', listener);
    });
  }

  private stopWatchingWindow(): void {
    const listener = this.statusListener;
    if (listener === undefined) {
      return;
    }
    this.statusListener = undefined;
    const win = this.mainWindow;
    if (win !== undefined) {
      this.windowCall('status events dropped', (): void => {
        win.off('windowStatusChange', listener);
      });
    }
  }

  private async tryWindow(label: string, call: () => Promise<void>): Promise<boolean> {
    try {
      await call();
      return true;
    } catch (e) {
      append_log(this.filesDir, 'window', 'window call ' + label + ' refused: ' + describe_error(e));
      return false;
    }
  }

  private windowCall(label: string, call: () => void): boolean {
    try {
      call();
      return true;
    } catch (e) {
      append_log(this.filesDir, 'window', 'window call ' + label + ' refused: ' + describe_error(e));
      return false;
    }
  }

  private readDisplaySize(): void {
    if (this.displayW > 0) {
      return;
    }
    try {
      const screen = display.getDefaultDisplaySync();
      this.displayW = screen.width;
      this.displayH = screen.height;
    } catch (e) {
      append_log(this.filesDir, 'window', 'display size unavailable: ' + describe_error(e));
    }
  }

  private displayLabel(): string {
    return this.displayW.toString() + 'x' + this.displayH.toString();
  }

  // The whole screen, starting at the top-left corner, in the pixels the window rect is reported
  // in. Worth logging, because a window that leaves a strip of desktop showing is not one the game
  // can use, and the presentation would otherwise look unchanged.
  private coversDisplay(win: window.Window): boolean {
    if (this.displayW <= 0 || this.displayH <= 0) {
      return false;
    }
    try {
      const rect = win.getWindowProperties().windowRect;
      return rect.left === 0 && rect.top === 0 && rect.width === this.displayW
        && rect.height === this.displayH;
    } catch (e) {
      return false;
    }
  }

  // The system bars as this window sees them. A window whose rect covers the display is not
  // necessarily the top thing on those pixels — the status bar is a system window — so the
  // reserved area and its visibility say whether the game really has the screen.
  private readScreenOwnership(win: window.Window): ScreenOwnership {
    try {
      const area = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      return new ScreenOwnership(area.topRect.height, area.bottomRect.height, area.visible, true);
    } catch (e) {
      return new ScreenOwnership(0, 0, false, false);
    }
  }

  // Everything about the window that is worth seeing after it was asked to be full screen: the
  // mode, the geometry, and whether anything is drawn over it. Every read can be refused by the
  // form factor, and a missing field only makes the line coarser, so each is guarded separately.
  private readFullscreen(win: window.Window): string {
    const parts: string[] = [];
    try {
      parts.push('status=' + win.getWindowStatus().toString());
    } catch (e) {
      parts.push('status=unavailable');
    }
    try {
      parts.push('immersive=' + win.getImmersiveModeEnabledState().toString());
    } catch (e) {
      parts.push('immersive=unavailable');
    }
    try {
      parts.push('layout=' + win.isImmersiveLayout().toString());
    } catch (e) {
      parts.push('layout=unavailable');
    }
    try {
      const rect = win.getWindowProperties().windowRect;
      parts.push('size=' + rect.left.toString() + ',' + rect.top.toString() + ' '
        + rect.width.toString() + 'x' + rect.height.toString());
      parts.push('covers=' + this.coversDisplay(win).toString());
    } catch (e) {
      parts.push('size=unavailable');
    }
    const owned = this.readScreenOwnership(win);
    parts.push(owned.known
      ? 'sys=' + owned.top.toString() + '+' + owned.bottom.toString()
        + (owned.drawn ? ',drawn' : ',hidden')
      : 'sys=unavailable');
    return parts.join(' ');
  }
  private pollCursor(): void {
    const request = sdl.consumeCursorRequest();
    if (request !== 0) {
      const wantsVisible = request > 0;
      if (wantsVisible !== this.engineCursorVisible) {
        this.engineCursorVisible = wantsVisible;
        // Kept for the log only: inside the game surface a request for the system
        // arrow is refused on purpose, and this line is what shows the engine asked.
        append_log(this.filesDir, 'pointer', 'engine wants the system pointer '
          + (wantsVisible ? 'visible' : 'hidden')
          + (wantsVisible && this.wantHidden() ? ' (refused: the game draws its own cursor)' : ''));
      }
    }
    this.tick += 1;
    if (this.windowId < 0) {
      this.ensureMainWindow();
    }
    this.applyCursor();
  }

  // The rule is geometric, not the engine's wish: while the pointer is over the
  // game surface only the game's own hand is drawn (this port has no hardware
  // cursor at all), so a system arrow there is always a duplicate. Anywhere else
  // — the log panel, the window chrome — the ordinary pointer has to be back.
  private wantHidden(): boolean {
    return this.starting && this.gameHovered;
  }

  private async applyCursor(): Promise<void> {
    const hidden = this.wantHidden();
    const changed = hidden !== this.appliedHidden;
    // A change acts immediately, otherwise the state is only re-asserted every
    // CURSOR_REASSERT_TICKS ticks; that is what keeps the arrow away after the
    // render service decides to draw it again.
    if (!changed && this.tick % CURSOR_REASSERT_TICKS !== 0) {
      return;
    }
    this.appliedHidden = hidden;
    const error = await this.setSystemCursor(!hidden);
    if (error.length > 0) {
      // Reported once per streak; the poll keeps retrying on its slow beat.
      if (!this.pointerErrorLogged) {
        this.pointerErrorLogged = true;
        append_log(this.filesDir, 'pointer', 'could not ' + (hidden ? 'hide' : 'show')
          + ' the system arrow: ' + error);
      }
      return;
    }
    if (changed) {
      append_log(this.filesDir, 'pointer', (hidden ? 'hid' : 'showed') + ' the system arrow, '
        + this.servicePointerState());
    }
    this.pointerErrorLogged = false;
  }

  // Returns '' on success or the error text; nothing here may reject, because a
  // rejection inside a timer callback would take the app down.
  private async setSystemCursor(visible: boolean): Promise<string> {
    try {
      await pointer.setPointerVisible(visible);
      if (visible && this.windowId >= 0) {
        await pointer.setPointerStyle(this.windowId, pointer.PointerStyle.DEFAULT);
      }
      return '';
    } catch (e) {
      return describe_error(e);
    }
  }

  // isPointerVisibleSync is the multimodal service's own record, not the pixels
  // on screen; it still separates a rejected call from one that was ignored.
  private servicePointerState(): string {
    try {
      return 'service says ' + (pointer.isPointerVisibleSync() ? 'visible' : 'hidden');
    } catch (e) {
      return 'service state unreadable: ' + describe_error(e);
    }
  }

  private onGameHover(isHover: boolean): void {
    if (isHover === this.gameHovered) {
      return;
    }
    this.gameHovered = isHover;
    append_log(this.filesDir, 'pointer', 'pointer ' + (isHover ? 'entered' : 'left') + ' the game surface');
    this.pollCursor();
  }

  // ---- keyboard evidence for the input round ----
  // Two independent observers of the same key press: this one is ArkUI handing the
  // event to the component, the engine logs what SDL hands the game. Which side of
  // that pair goes silent says whether the surface never had focus or whether SDL's
  // native key callback simply did not fire.

  private onGameFocus(isFocused: boolean): void {
    append_log(this.filesDir, 'input',
      'game surface ' + (isFocused ? 'gained' : 'lost') + ' focus, key trace left '
        + this.keyTraceLeft.toString());
  }

  private logKeyPress(code: number, isDown: boolean): void {
    if (this.keyTraceLeft <= 0) {
      return;
    }
    this.keyTraceLeft--;
    append_log(this.filesDir, 'input',
      'arkui key ' + code.toString() + (isDown ? ' down' : ' up')
        + ' (' + this.keyTraceLeft.toString() + ' left)');
  }

  // defaultFocus only applies when the page first builds, and the game surface is
  // created after the start button is pressed, so focus also has to be asked for
  // explicitly. The name is the XComponent id; a miss throws 150001..150003 and an
  // uncaught throw inside a timer takes the app down, hence the guard and the retry.
  private focusGameSurface(attempt: number): void {
    if (attempt > 4) {
      append_log(this.filesDir, 'input', 'gave up asking for game surface focus');
      return;
    }
    try {
      this.getUIContext().getFocusController().requestFocus('SDL_XComponent');
      append_log(this.filesDir, 'input', 'requested focus for the game surface, attempt '
        + attempt.toString());
    } catch (e) {
      append_log(this.filesDir, 'input', 'requestFocus failed (attempt ' + attempt.toString()
        + '): ' + describe_error(e));
      setTimeout(() => {
        this.focusGameSurface(attempt + 1);
      }, 250);
    }
  }

  // ---- save data export/import (the game's Export/Import Saves entries) ----

  private pollSaveTransfer(): void {
    if (this.saveTransferBusy) {
      return;
    }
    const request = sdl.consumeSaveTransferRequest();
    if (request === 1) {
      this.saveTransferBusy = true;
      this.runExportSave().finally(() => {
        this.saveTransferBusy = false;
      });
    } else if (request === 2) {
      this.saveTransferBusy = true;
      this.runImportSave().finally(() => {
        this.saveTransferBusy = false;
      });
    }
  }

  // What a backup consists of: one archive per hero plus the settings file. The log
  // files and the installed game archives that share the folder are not progress.
  private listSaveFiles(dir: string): string[] {
    let names: string[] = [];
    try {
      names = this.listNames(dir);
    } catch (e) {
      return [];
    }
    const saves: string[] = [];
    for (const name of names) {
      if ((name.endsWith(SAVE_SUFFIX) || name === INI_NAME)
        && this.isFile(this.joinPath(dir, name))) {
        saves.push(name);
      }
    }
    return saves;
  }

  private saveStamp(): string {
    const d = new Date();
    const mm = d.getMonth() + 1;
    const dd = d.getDate();
    const hh = d.getHours();
    const mi = d.getMinutes();
    return '' + d.getFullYear() + (mm < 10 ? '0' : '') + mm + (dd < 10 ? '0' : '') + dd
      + '_' + (hh < 10 ? '0' : '') + hh + (mi < 10 ? '0' : '') + mi;
  }

  private reportSaveError(stage: string, e: Object): void {
    const message = describe_error(e);
    hilog.error(DOMAIN, TAG, 'save transfer failed (%{public}s): %{public}s', stage, message);
    append_log(this.filesDir, 'saves', 'failed (' + stage + '): ' + message);
    this.toast('存档操作失败（' + stage + '）：' + message);
  }

  // Reads only, so a running game is unaffected: the saves are copied into a staging
  // folder and handed over as one zip the player names in the system picker.
  private async runExportSave(): Promise<void> {
    const names = this.listSaveFiles(this.gameDir);
    if (names.length === 0) {
      this.toast('还没有可导出的存档');
      sdl.reportSaveTransferResult(-1);
      return;
    }
    const context = this.getUIContext().getHostContext();
    if (context === undefined) {
      sdl.reportSaveTransferResult(-1);
      return;
    }
    let uris: string[] = [];
    try {
      const options = new picker.DocumentSaveOptions();
      options.newFileNames = ['HDevilutionX_Saves_' + this.saveStamp() + '.zip'];
      options.fileSuffixChoices = ['压缩包|.zip'];
      const documentPicker = new picker.DocumentViewPicker(context);
      uris = await documentPicker.save(options);
    } catch (e) {
      this.reportSaveError('选择保存位置', e);
      sdl.reportSaveTransferResult(-1);
      return;
    }
    if (uris.length === 0) {
      // Cancelled. The engine treats 0 as nothing pending and says nothing.
      sdl.reportSaveTransferResult(0);
      return;
    }
    const stage = this.cacheDir + '/hdx_export';
    const zipPath = this.cacheDir + '/hdx_save_export.zip';
    try {
      this.removeTree(stage);
      this.ensureDir(stage + '/' + SAVE_ROOT_NAME);
      for (const name of names) {
        this.copySandboxFile(this.joinPath(this.gameDir, name),
          this.joinPath(stage + '/' + SAVE_ROOT_NAME, name));
      }
      const zipOptions: zlib.Options = {};
      await zlib.compressFile(stage, zipPath, zipOptions);
      const dst = fileIo.openSync(uris[0],
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      try {
        const src = fileIo.openSync(zipPath, fileIo.OpenMode.READ_ONLY);
        try {
          fileIo.copyFileSync(src.fd, dst.fd);
        } finally {
          fileIo.closeSync(src);
        }
      } finally {
        fileIo.closeSync(dst);
      }
      append_log(this.filesDir, 'saves', 'exported ' + names.length.toString() + ' file(s): ' + names.join(', '));
      this.toast('存档已导出');
      sdl.reportSaveTransferResult(1);
    } catch (e) {
      this.reportSaveError('导出存档', e);
      sdl.reportSaveTransferResult(-1);
    } finally {
      this.removeTree(stage);
      this.removeTree(zipPath);
    }
  }

  // A backup is stored as a "userdata" folder, but the layout of a zip written by
  // other tools is not knowable, so accept the save files at any of the top levels.
  private findSaveRoot(dir: string, depth: number = 0): string {
    if (this.listSaveFiles(dir).length > 0) {
      return dir;
    }
    if (depth >= 2) {
      return '';
    }
    let names: string[] = [];
    try {
      names = this.listNames(dir);
    } catch (e) {
      return '';
    }
    for (const name of names) {
      if (name === SAVE_ROOT_NAME && this.isDir(this.joinPath(dir, name))) {
        const found = this.findSaveRoot(this.joinPath(dir, name), depth + 1);
        if (found.length > 0) {
          return found;
        }
      }
    }
    for (const name of names) {
      const sub = this.joinPath(dir, name);
      if (this.isDir(sub)) {
        const found = this.findSaveRoot(sub, depth + 1);
        if (found.length > 0) {
          return found;
        }
      }
    }
    return '';
  }

  private async runImportSave(): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (context === undefined) {
      sdl.reportSaveTransferResult(-1);
      return;
    }
    let uris: string[] = [];
    try {
      const options = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 1;
      options.fileSuffixFilters = ['压缩包|.zip,.ZIP'];
      options.defaultFilePathUri = PICKER_START_URI;
      const documentPicker = new picker.DocumentViewPicker(context);
      uris = await documentPicker.select(options);
    } catch (e) {
      this.reportSaveError('选择压缩包', e);
      sdl.reportSaveTransferResult(-1);
      return;
    }
    if (uris.length === 0) {
      sdl.reportSaveTransferResult(0);
      return;
    }
    const zipPath = this.cacheDir + '/hdx_save_import.zip';
    const extractDir = this.cacheDir + '/hdx_save_import';
    const backupDir = this.gameDir + SAVE_IMPORT_BACKUP_SUFFIX;
    try {
      this.removeTree(zipPath);
      this.removeTree(extractDir);
      // decompressFile refuses to create the directory it is told to unpack into.
      this.ensureDir(extractDir);
      this.copyGrantedFile(uris[0], '', zipPath);
      await zlib.decompressFile(zipPath, extractDir);
      const root = this.findSaveRoot(extractDir);
      const names = this.listSaveFiles(root);
      if (names.length === 0) {
        throw new Error('压缩包里没有找到存档（' + SAVE_SUFFIX + ' 或 ' + INI_NAME + '）');
      }
      this.replaceSaveFiles(root, names, backupDir);
      append_log(this.filesDir, 'saves', 'imported ' + names.length.toString() + ' file(s): ' + names.join(', '));
      this.toast('存档已导入');
      sdl.reportSaveTransferResult(2);
    } catch (e) {
      this.reportSaveError('导入存档', e);
      sdl.reportSaveTransferResult(-1);
    } finally {
      this.removeTree(zipPath);
      this.removeTree(extractDir);
      this.removeTree(backupDir);
    }
  }

  // Whole replace, never a merge. The current saves are moved out first, so a copy
  // that fails halfway puts the originals back instead of leaving a mixed set. Only
  // the save files are touched: the archives and logs in the same folder stay.
  private replaceSaveFiles(srcRoot: string, names: string[], backupDir: string): void {
    this.removeTree(backupDir);
    this.ensureDir(backupDir);
    const replaced = this.listSaveFiles(this.gameDir);
    for (const name of replaced) {
      fileIo.renameSync(this.joinPath(this.gameDir, name), this.joinPath(backupDir, name));
    }
    try {
      for (const name of names) {
        this.copySandboxFile(this.joinPath(srcRoot, name), this.joinPath(this.gameDir, name));
      }
    } catch (e) {
      for (const name of replaced) {
        const target = this.joinPath(this.gameDir, name);
        if (this.isFile(target)) {
          fileIo.unlinkSync(target);
        }
        fileIo.renameSync(this.joinPath(backupDir, name), target);
      }
      throw e as Error;
    }
    this.removeTree(backupDir);
  }

  private copySandboxFile(src: string, dst: string): void {
    const srcFile = fileIo.openSync(src, fileIo.OpenMode.READ_ONLY);
    try {
      // The destination of copyFileSync has to be a plain path, which the sandbox is.
      fileIo.copyFileSync(srcFile.fd, dst);
    } finally {
      fileIo.closeSync(srcFile);
    }
  }

  // rmdirSync only removes an empty directory, so a staged tree has to be walked.
  private removeTree(path: string): void {
    if (!this.exists(path)) {
      return;
    }
    try {
      if (this.isDir(path)) {
        for (const name of this.listNames(path)) {
          this.removeTree(this.joinPath(path, name));
        }
        fileIo.rmdirSync(path);
      } else {
        fileIo.unlinkSync(path);
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'failed to remove %{public}s', path);
    }
  }

  @Builder
  private DataView() {
    Column() {
      Text('HDevilutionX')
        .fontSize(32)
        .fontWeight(FontWeight.Bold)
        .fontColor('#C8A24A')
      Text('首次运行需要导入游戏文件')
        .fontSize(18)
        .fontColor('#6FA8DC')
        .margin({ top: 24 })
      Text('本程序不含《暗黑破坏神》本体，需要你自己拥有的一份原版文件：选择装有 '
        + MAIN_MPQS[0] + '（或共享版的 ' + MAIN_MPQS[1] + '）的文件夹即可，'
        + '资料片 hellfire.mpq / hfmusic.mpq / hfvoice.mpq 等会被一并识别。'
        + '文件会复制进应用私有目录，只有本机可见。')
        .fontSize(14)
        .fontColor('#909090')
        .textAlign(TextAlign.Center)
        .margin({ top: 12 })
        .padding({ left: 24, right: 24 })
      Button('选择游戏文件夹')
        .width(260)
        .height(44)
        .margin({ top: 36 })
        .enabled(!this.busy)
        .onClick(() => {
          this.pickFolder();
        })
      if (this.busy) {
        LoadingProgress()
          .width(36)
          .height(36)
          .margin({ top: 24 })
      }
      if (this.status.length > 0) {
        Text(this.status)
          .fontSize(13)
          .fontColor(this.busy ? '#6FA8DC' : '#E57373')
          .textAlign(TextAlign.Center)
          .margin({ top: 16 })
          .padding({ left: 24, right: 24 })
      }
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor('#141210')
  }

  build() {
    Stack() {
      // Creating the XComponent is what launches the engine, and tearing it down
      // would take the surface away from a running game, so this only ever moves
      // forward: import screen -> game.
      if (this.starting) {
        GameView({
          onHoverChange: (isHover: boolean): void => {
            this.onGameHover(isHover);
          },
          onFocusChange: (isFocused: boolean): void => {
            this.onGameFocus(isFocused);
          },
          onKeyPress: (code: number, isDown: boolean): void => {
            this.logKeyPress(code, isDown);
          }
        })
          .width('100%')
          .height('100%')
      } else {
        this.DataView()
      }
      // Over both the import screen and the game: a failed startup is the one
      // thing worth reading about.
      if (SHOW_LOG_PANEL) {
        LogPanel({ filesDir: this.filesDir })
          .margin({ left: 16, top: 16 })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Color.Black)
    .alignContent(Alignment.TopStart)
  }
}
