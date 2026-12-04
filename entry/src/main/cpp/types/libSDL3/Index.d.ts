import { abilityAccessCtrl, UIAbility } from '@kit.AbilityKit';

export const provideArkTSObjects: (
  ability: UIAbility,
  atManager: abilityAccessCtrl.AtManager,
  locale: intl.Locale,
  // Native code looks `setPointerVisibleSync` up as a member of this object, so it must be
  // an object owning the method rather than the bare function.
  pointer: Object,
  imeController: Object
) => void;

// 0: nothing pending, 1: the game requests fullscreen, 2: it requests a window.
export const consumeWindowModeRequest: () => number;

// The shell reports the window mode it restored at startup; the game adopts it
// so its Full Screen option matches the actual window.
export const reportWindowMode: (fullscreen: boolean) => void;

// 0: nothing pending, -1: hide the pointer, otherwise SDL_SystemCursor + 1.
export const consumeCursorRequest: () => number;

// 0: nothing pending, 1: the game requests a save export, 2: a save import.
export const consumeSaveTransferRequest: () => number;

// The shell reports the outcome of the picker flow: 0 cancelled, 1 exported,
// 2 imported (the game reloads its profiles), negative failed.
export const reportSaveTransferResult: (result: number) => void;

// Pause/resume all game audio devices (window minimized or restored).
export const setAppAudible: (audible: boolean) => void;

// Mirror the main window's focus/minimize state into SDL window events; the
// game pauses on focus loss/minimize. SDL dedupes identical reports.
export const reportWindowState: (focused: boolean, minimized: boolean) => void;

// The shell claimed ESC with a window shortcut (so the system leaves the
// immersive window alone); hand the press to the game so its menus still work.
export const sendEscape: () => void;
