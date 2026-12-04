import { abilityAccessCtrl, AbilityConstant, errorManager, UIAbility, Want } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { i18n } from '@kit.LocalizationKit';
import { inputMethod } from '@kit.IMEKit';
import { pointer } from '@kit.InputKit';
import sdl from 'libSDL3.so';
import { append_log } from '../utils/AppLog';

const DOMAIN = 0x0000;
const TAG = 'HDX/STARTUP';

function describe(e: Object): string {
  const err = e as BusinessError;
  return err.code !== undefined ? '[' + err.code + '] ' + err.message : String(e);
}

// The native side hides the system arrow by looking the method up on whatever object it
// was handed, so this has to be an object and not `pointer.setPointerVisibleSync` itself
// (which is what SDL's own sample passes, and which silently resolves to nothing).
class PointerVisibility {
  private filesDir: string = '';

  constructor(filesDir: string) {
    this.filesDir = filesDir;
  }

  setPointerVisibleSync(visible: boolean): void {
    try {
      pointer.setPointerVisibleSync(visible);
      // isPointerVisibleSync reports what the multimodal service recorded for this
      // process, not what the render service finally draws, so it only proves the
      // call landed. The shell re-asserts the state from its poll loop.
      append_log(this.filesDir, 'pointer', 'native requested ' + (visible ? 'visible' : 'hidden')
        + ', service says ' + (pointer.isPointerVisibleSync() ? 'visible' : 'hidden'));
    } catch (e) {
      // Without this the game keeps drawing its own cursor next to a system arrow and
      // nothing says why.
      append_log(this.filesDir, 'pointer', 'setPointerVisibleSync(' + visible + ') failed: ' + describe(e));
    }
  }
}

export default class EntryAbility extends UIAbility {
  private filesDir: string = '';
  private errorObserver: errorManager.GlobalObserver = (err: errorManager.GlobalError): void => {
    const detail = err !== undefined && err.message !== undefined ? err.message : String(err);
    hilog.error(DOMAIN, TAG, 'global ArkTS error: %{public}s', detail);
    append_log(this.filesDir, 'ability', 'uncaught ArkTS error: ' + detail);
  };

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.filesDir = this.context.getApplicationContext().filesDir;
    // Registered before SDL takes over so an ArkTS-side crash later still leaves
    // a line in the run log; the engine itself never reaches here.
    try {
      errorManager.on('globalErrorOccurred', this.errorObserver);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'errorManager unavailable: %{public}s', describe(e));
    }

    hilog.info(DOMAIN, TAG, '%{public}s', 'Handing control from ArkTS to native SDL.');
    try {
      // SDL needs these ArkTS objects to drive the ability, the window and the
      // input methods from C; the call also installs SDL's own ability callbacks,
      // which is why this class has no onWindowStageCreate of its own.
      //
      // ONLY EVER ADD PARAMETERS TO THIS CALL — the native side aborts when the
      // argument count is not the one it was built for.
      sdl.provideArkTSObjects(this, abilityAccessCtrl.createAtManager(), i18n.System,
        new PointerVisibility(this.filesDir), inputMethod.getController());
      append_log(this.filesDir, 'ability', 'ArkTS objects handed to SDL');
    } catch (e) {
      // Without these objects SDL never creates the window: report and stop.
      hilog.error(DOMAIN, TAG, 'provideArkTSObjects failed: %{public}s', describe(e));
      append_log(this.filesDir, 'ability', 'provideArkTSObjects failed: ' + describe(e));
    }
  }

  onDestroy(): void {
    try {
      errorManager.off('globalErrorOccurred', this.errorObserver);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'errorManager.off failed: %{public}s', describe(e));
    }
  }
}
