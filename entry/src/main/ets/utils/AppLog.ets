import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';

// Shell-side timeline log, written by append_log below.
const LOG_DIR_NAME: string = 'logs';
const LOG_FILE_NAME: string = 'hdx.log';

// Where the engine puts its own files: SDL_GetPrefPath("diasurgical",
// "devilution") on OpenHarmony is "<application filesDir>/devilution/", because
// src/filesystem/openharmony/SDL_sysfilesystem.c appends only the app name. The
// game archives are imported there and Source/diablo.cpp writes run.log there.
export const ENGINE_DIR_NAME: string = 'devilution';
const ENGINE_LOG_NAME: string = 'run.log';
const ENGINE_LOG_PREV_NAME: string = 'prev_run.log';
// Written by Source/platform/ohos/ohos_diagnostic.cpp; present as soon as the
// engine reaches DiabloMain, and appended to when it dies.
const ENGINE_CRASH_NAME: string = 'crash.log';

// Roughly the last screenful at 11fp monospace; both writers rotate or restart
// the file long before it could grow past what a single read can hold.
export const LOG_TAIL_BYTES: number = 64 * 1024;

export const LOG_SOURCES: string[] = ['引擎', '上次引擎', '崩溃', '界面'];

function join(filesDir: string, name: string): string {
  return filesDir.endsWith('/') ? filesDir + name : filesDir + '/' + name;
}

export function log_file_path(filesDir: string): string {
  if (filesDir.length === 0) {
    return '';
  }
  return join(join(filesDir, LOG_DIR_NAME), LOG_FILE_NAME);
}

function engine_file(filesDir: string, name: string): string {
  if (filesDir.length === 0) {
    return '';
  }
  return join(join(filesDir, ENGINE_DIR_NAME), name);
}

export function engine_log_path(filesDir: string, previous: boolean): string {
  return engine_file(filesDir, previous ? ENGINE_LOG_PREV_NAME : ENGINE_LOG_NAME);
}

export function engine_crash_path(filesDir: string): string {
  return engine_file(filesDir, ENGINE_CRASH_NAME);
}

export function log_path_for(filesDir: string, source: number): string {
  if (source === 1) {
    return engine_log_path(filesDir, true);
  }
  if (source === 2) {
    return engine_crash_path(filesDir);
  }
  if (source === 3) {
    return log_file_path(filesDir);
  }
  return engine_log_path(filesDir, false);
}

function pad(value: number, width: number): string {
  const text = value.toString();
  return text.length >= width ? text : '0'.repeat(width - text.length) + text;
}

// Same "<HH:MM:SS.mmm>  " prefix the engine's own log lines carry, so shell and
// engine entries interleave into one readable timeline.
function stamp(): string {
  const now = new Date();
  return pad(now.getHours(), 2) + ':' + pad(now.getMinutes(), 2) + ':' +
    pad(now.getSeconds(), 2) + '.' + pad(now.getMilliseconds(), 3) + '  ';
}

function is_dir(path: string): boolean {
  try {
    return fileIo.statSync(path).isDirectory();
  } catch (err) {
    return false;
  }
}

function ensure_log_dir(filesDir: string): boolean {
  const dir = join(filesDir, LOG_DIR_NAME);
  if (is_dir(dir)) {
    return true;
  }
  try {
    // mkdirSync(path, true) still throws 13900015 when the leaf exists.
    fileIo.mkdirSync(dir, true);
    return true;
  } catch (err) {
    return is_dir(dir);
  }
}

export function append_log(filesDir: string, tag: string, message: string): void {
  const path = log_file_path(filesDir);
  if (path.length === 0 || !ensure_log_dir(filesDir)) {
    return;
  }
  let file: fileIo.File | undefined = undefined;
  try {
    file = fileIo.openSync(path,
      fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.APPEND);
    fileIo.writeSync(file.fd, stamp() + '[shell] ' + tag + ': ' + message + '\n');
  } catch (err) {
    // A log that cannot be written must not break the flow it describes; hilog
    // still carries the same events.
  } finally {
    if (file !== undefined) {
      fileIo.closeSync(file);
    }
  }
}

export function read_log_tail(path: string, maxBytes: number): string[] {
  if (path.length === 0 || !fileIo.accessSync(path)) {
    return [];
  }
  let file: fileIo.File | undefined = undefined;
  try {
    const size = fileIo.statSync(path).size;
    const length = size < maxBytes ? size : maxBytes;
    const buffer = new ArrayBuffer(length);
    file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
    const raf = fileIo.createRandomAccessFileSync(file, fileIo.OpenMode.READ_ONLY);
    raf.setFilePointer(size - length);
    const read = raf.readSync(buffer);
    const decoder = util.TextDecoder.create('utf-8');
    const lines = decoder.decodeToString(new Uint8Array(buffer, 0, read)).split('\n');
    // The first line of a truncated read is a fragment of a longer one.
    if (size > length && lines.length > 0) {
      lines.shift();
    }
    while (lines.length > 0 && lines[lines.length - 1].length === 0) {
      lines.pop();
    }
    return lines;
  } catch (err) {
    return [];
  } finally {
    if (file !== undefined) {
      fileIo.closeSync(file);
    }
  }
}
