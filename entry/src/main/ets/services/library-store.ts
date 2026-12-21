import { util } from '@kit.ArkTS';
import { fileIo } from '@kit.CoreFileKit';
import { StorageService } from './storage';

const LIBRARY_FILE_NAME: string = 'library-v1.json';
const LIBRARY_TEMP_FILE_NAME: string = 'library-v1.json.tmp';
const SNAPSHOT_VERSION: number = 1;
const READ_CHUNK_SIZE: number = 8192;
const ENOENT_BUSINESS_CODE: number = 13900002;

/** 文件或系统错误上用于判断 ENOENT 的最小字段形状，避免引入额外平台类型。 */
interface ErrorWithCode {
  code?: number | string;
  errno?: number;
}

/** 写入文件的单一 JSON 快照结构。 */
class LibraryFileRecord {
  version: number;
  beans: string;
  logs: string;

  constructor(version: number, beans: string, logs: string) {
    this.version = version;
    this.beans = beans;
    this.logs = logs;
  }
}

/** 豆仓与咖啡记录的完整字符串快照。 */
export class LibrarySnapshot {
  readonly beans: string;
  readonly logs: string;

  constructor(beans: string, logs: string) {
    this.beans = beans;
    this.logs = logs;
  }
}

/**
 * 豆仓 / 咖啡记录快照存储。
 *
 * 新格式：filesDir/library-v1.json，内容 { version: 1, beans, logs }。
 * 未迁移时（仅正式文件不存在即 ENOENT）严格读取旧 happyrun_beans 偏好库；
 * 不删除旧偏好库，只有调用 save() 成功后才切换到文件。
 * 调用方负责串行调用 load/save；任何失败均抛错，不静默回退或返回空快照。
 */
export class LibraryStore {
  private static pathIn(filesDir: string, fileName: string): string {
    if (filesDir.endsWith('/')) {
      return filesDir + fileName;
    }
    return filesDir + '/' + fileName;
  }

  private static isNoSuchFile(error: unknown): boolean {
    if (error === null || typeof error !== 'object') {
      return false;
    }
    const detail: ErrorWithCode = error as ErrorWithCode;
    return detail.code === 'ENOENT' || detail.code === ENOENT_BUSINESS_CODE || detail.errno === 2;
  }

  private static validateSnapshot(snapshot: LibrarySnapshot): void {
    if (snapshot === null || snapshot === undefined) {
      throw new Error('Library snapshot is missing');
    }
    if (typeof snapshot.beans !== 'string' || typeof snapshot.logs !== 'string') {
      throw new Error('Library snapshot fields must be strings');
    }
  }

  private static parseSnapshot(text: string): LibrarySnapshot {
    let parsed: Object | null = null;
    try {
      parsed = JSON.parse(text) as Object | null;
    } catch (error) {
      throw new Error('Invalid library snapshot JSON');
    }
    if (parsed === null || typeof parsed !== 'object') {
      throw new Error('Invalid library snapshot shape');
    }
    const record: LibraryFileRecord = parsed as LibraryFileRecord;
    if (Object.keys(record).length !== 3) {
      throw new Error('Invalid library snapshot shape');
    }
    if (record.version !== SNAPSHOT_VERSION || typeof record.beans !== 'string' ||
      typeof record.logs !== 'string') {
      throw new Error('Invalid library snapshot fields');
    }
    return new LibrarySnapshot(record.beans, record.logs);
  }

  private static sameBytes(left: Uint8Array, right: Uint8Array): boolean {
    if (left.length !== right.length) {
      return false;
    }
    for (let index = 0; index < left.length; index++) {
      if (left[index] !== right[index]) {
        return false;
      }
    }
    return true;
  }

  /**
   * 生成可交给 fileIo.write 的 ArrayBuffer：
   * 仅当视图完整覆盖 ArrayBuffer 底层缓冲时零拷贝；否则复制当前切片，保留视图偏移与长度语义。
   */
  private static bytesForWrite(bytes: Uint8Array, offset: number): ArrayBuffer {
    const backing: ArrayBufferLike = bytes.buffer;
    if (offset === 0 && bytes.byteOffset === 0 && bytes.byteLength === backing.byteLength &&
      backing instanceof ArrayBuffer) {
      return backing;
    }
    const copy: ArrayBuffer = new ArrayBuffer(bytes.length - offset);
    new Uint8Array(copy).set(bytes.subarray(offset));
    return copy;
  }

  private static async writeAll(fd: number, bytes: Uint8Array): Promise<void> {
    let offset: number = 0;
    while (offset < bytes.length) {
      const remaining: number = bytes.length - offset;
      const buffer: ArrayBuffer = LibraryStore.bytesForWrite(bytes, offset);
      let written: number = 0;
      try {
        written = await fileIo.write(fd, buffer);
      } catch (error) {
        throw error as Error;
      }
      if (typeof written !== 'number' || written <= 0 || written > remaining ||
        Math.floor(written) !== written) {
        throw new Error('Library snapshot write failed');
      }
      offset += written;
    }
  }

  private static async readOpenedFile(file: fileIo.File): Promise<Uint8Array> {
    try {
      const chunks: Uint8Array[] = [];
      let total: number = 0;
      let finished: boolean = false;
      while (!finished) {
        const buffer: ArrayBuffer = new ArrayBuffer(READ_CHUNK_SIZE);
        let count: number = 0;
        try {
          count = await fileIo.read(file.fd, buffer);
        } catch (error) {
          throw error as Error;
        }
        if (typeof count !== 'number' || count < 0 || count > READ_CHUNK_SIZE ||
          Math.floor(count) !== count) {
          throw new Error('Library snapshot read failed');
        }
        if (count === 0) {
          finished = true;
        } else {
          chunks.push(new Uint8Array(buffer, 0, count));
          total += count;
        }
      }
      const result: Uint8Array = new Uint8Array(total);
      let offset: number = 0;
      for (let index = 0; index < chunks.length; index++) {
        result.set(chunks[index], offset);
        offset += chunks[index].length;
      }
      return result;
    } finally {
      try {
        await fileIo.close(file);
      } catch (error) {
        throw error as Error;
      }
    }
  }

  private static async readFile(path: string): Promise<Uint8Array> {
    let file: fileIo.File | null = null;
    try {
      file = await fileIo.open(path, fileIo.OpenMode.READ_ONLY);
    } catch (error) {
      throw error as Error;
    }
    return await LibraryStore.readOpenedFile(file as fileIo.File);
  }

  private static async loadLegacy(): Promise<LibrarySnapshot> {
    const beans: string | null = await StorageService.loadBeans();
    const logs: string | null = await StorageService.loadCoffeeLogs();
    return new LibrarySnapshot(beans === null ? '' : beans, logs === null ? '' : logs);
  }

  /** 读取快照；正式文件仅 ENOENT 时读旧偏好库，其余错误一律抛出。 */
  static async load(): Promise<LibrarySnapshot> {
    const context = StorageService.appContext();
    if (context === null) {
      throw new Error('StorageService is not initialized');
    }
    const path: string = LibraryStore.pathIn(context.filesDir, LIBRARY_FILE_NAME);
    let file: fileIo.File | null = null;
    try {
      file = await fileIo.open(path, fileIo.OpenMode.READ_ONLY);
    } catch (error) {
      if (LibraryStore.isNoSuchFile(error)) {
        return await LibraryStore.loadLegacy();
      }
      throw error as Error;
    }
    const bytes: Uint8Array = await LibraryStore.readOpenedFile(file);
    const decoderOptions: util.TextDecoderOptions = { fatal: true };
    const text: string = util.TextDecoder.create('utf-8', decoderOptions).decodeToString(bytes);
    return LibraryStore.parseSnapshot(text);
  }

  /** 原子保存快照：同目录临时文件 → fsync → close → 回读一致 → rename。 */
  static async save(snapshot: LibrarySnapshot): Promise<void> {
    LibraryStore.validateSnapshot(snapshot);
    const context = StorageService.appContext();
    if (context === null) {
      throw new Error('StorageService is not initialized');
    }
    const targetPath: string = LibraryStore.pathIn(context.filesDir, LIBRARY_FILE_NAME);
    const tempPath: string = LibraryStore.pathIn(context.filesDir, LIBRARY_TEMP_FILE_NAME);
    const record: LibraryFileRecord = new LibraryFileRecord(
      SNAPSHOT_VERSION, snapshot.beans, snapshot.logs);
    const text: string = JSON.stringify(record);
    const bytes: Uint8Array = util.TextEncoder.create('utf-8').encodeInto(text);

    let renamed: boolean = false;
    try {
      const file: fileIo.File = await fileIo.open(tempPath,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      try {
        await LibraryStore.writeAll(file.fd, bytes);
        await fileIo.fsync(file.fd);
      } finally {
        await fileIo.close(file);
      }
      const readback: Uint8Array = await LibraryStore.readFile(tempPath);
      if (!LibraryStore.sameBytes(readback, bytes)) {
        throw new Error('Library snapshot readback mismatch');
      }
      await fileIo.rename(tempPath, targetPath);
      renamed = true;
    } catch (error) {
      if (!renamed) {
        try {
          await fileIo.unlink(tempPath);
        } catch (cleanupError) {
          // 清理失败不覆盖原始失败原因。
        }
      }
      throw error as Error;
    }
  }
}
