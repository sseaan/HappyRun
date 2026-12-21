import { Bean, BeanAmount, BeanRules } from '../domain/bean';
import { CoffeeLog } from '../domain/coffee-log';
import { BeanCodec, CoffeeLogCodec } from '../domain/library-codec';
import { CoffeeLogIndex, CoffeeLogIndexReader } from '../domain/coffee-log-index';
import { LibrarySnapshot, LibraryStore } from '../services/library-store';
import { StickerImageService } from '../services/sticker-image';

const LIBRARY_STATE_KEY: string = 'libraryState';
const BEAN_DATA_KEY: string = 'beanData';
const COFFEE_LOG_DATA_KEY: string = 'coffeeLogData';
const BEAN_REVISION_KEY: string = 'beanRevision';
const COFFEE_LOG_REVISION_KEY: string = 'coffeeLogRevision';

const OP_UPSERT_BEAN: number = 0;
const OP_REMOVE_BEAN: number = 1;
const OP_DEDUCT_BEAN: number = 2;
const OP_ADD_LOG: number = 3;
const OP_UPDATE_LOG: number = 4;
const OP_REMOVE_LOG: number = 5;

const EDITING_UNSPECIFIED: number = 0;
const EDITING_ADD_ONLY: number = 1;
const EDITING_UPDATE_ONLY: number = 2;

export class LibraryState {
  static readonly NOT_STARTED: number = 0;
  static readonly LOADING: number = 1;
  static readonly READY: number = 2;
  static readonly FAILED: number = 3;
}

class LibraryRequest {
  readonly kind: number;
  readonly bean: Bean | null;
  readonly log: CoffeeLog | null;
  readonly id: string;
  readonly grams: number;
  readonly editing: number;
  /** 豆子 upsert 提交时的 beanData 快照，用于检测同一豆子是否被其它事务改变。 */
  readonly baseBeanData: string;

  constructor(kind: number, bean: Bean | null, log: CoffeeLog | null, id: string,
    grams: number, editing: number, baseBeanData: string) {
    this.kind = kind;
    this.bean = bean;
    this.log = log;
    this.id = id;
    this.grams = grams;
    this.editing = editing;
    this.baseBeanData = baseBeanData;
  }
}

/**
 * 豆仓与咖啡记录的统一加载 / 原子提交 ViewModel。
 *
 * 状态（AppStorage 'libraryState'）：0 未开始、1 加载中、2 就绪、3 失败。
 * 写入仅在就绪后排队串行执行：每项任务在队列内重新读取最新数据，在独立副本上
 * 计算与校验；校验生成编码可重新解码后一次 save 两个列表，成功才发布数据、
 * 递增版本并清理不再被任何豆子或记录引用的旧图。失败不改内存、不删图。
 *
 * 本文件不依赖 BeanVM / CoffeeLogVM，避免循环依赖。
 */
export class LibraryVM {
  private static loading: Promise<boolean> | null = null;
  private static generation: number = 0;
  private static commitTail: Promise<void> = Promise.resolve();
  /** 唯一私有的记录索引缓存：始终对应当前 raw，查询结果均为独立副本。 */
  private static cachedLogRaw: string = '';
  private static cachedLogIndex: CoffeeLogIndexReader | null = new CoffeeLogIndex([]);
  private static readonly EMPTY_LOG_INDEX: CoffeeLogIndexReader = new CoffeeLogIndex([]);

  static init(): void {
    if (AppStorage.get<number>(LIBRARY_STATE_KEY) === undefined) {
      AppStorage.setOrCreate(LIBRARY_STATE_KEY, LibraryState.NOT_STARTED);
    }
  }

  static state(): number {
    const value: number | undefined = AppStorage.get<number>(LIBRARY_STATE_KEY);
    return value === undefined ? LibraryState.NOT_STARTED : value;
  }

  /**
   * 当前 raw 的只读记录索引：命中加载/保存时严格校验解码结果或上次按需解码则直接返回；
   * raw 不一致时按需严格解码并重建（直接改 raw 的测试路径保持可用），查询接口只给副本。
   */
  static logIndexForRaw(raw: string): CoffeeLogIndexReader {
    const cached: CoffeeLogIndexReader | null = LibraryVM.cachedLogIndex;
    if (cached !== null && LibraryVM.cachedLogRaw === raw) {
      return cached;
    }
    try {
      const decoded: CoffeeLog[] = CoffeeLogCodec.decodeList(raw);
      const index: CoffeeLogIndexReader = new CoffeeLogIndex(decoded);
      LibraryVM.cachedLogRaw = raw;
      LibraryVM.cachedLogIndex = index;
      return index;
    } catch (error) {
      return LibraryVM.EMPTY_LOG_INDEX;
    }
  }

  private static rememberLogIndex(raw: string, logs: CoffeeLog[]): void {
    if (LibraryVM.cachedLogIndex !== null && LibraryVM.cachedLogRaw === raw) {
      return;
    }
    LibraryVM.cachedLogRaw = raw;
    LibraryVM.cachedLogIndex = new CoffeeLogIndex(logs);
  }

  /** 首次加载或失败后重试；重复调用复用进行中的任务，迟到的结果不会覆盖新状态。 */
  static load(): Promise<boolean> {
    const current: number = LibraryVM.state();
    if (current === LibraryState.READY) {
      return Promise.resolve(true);
    }
    if (current === LibraryState.LOADING) {
      if (LibraryVM.loading !== null) {
        return LibraryVM.loading;
      }
      return Promise.resolve(false);
    }
    const generation: number = LibraryVM.generation + 1;
    LibraryVM.generation = generation;
    AppStorage.setOrCreate(LIBRARY_STATE_KEY, LibraryState.LOADING);
    const task: Promise<boolean> = LibraryVM.runLoad(generation);
    LibraryVM.loading = task;
    task.then(() => {
      if (LibraryVM.generation === generation && LibraryVM.loading === task) {
        LibraryVM.loading = null;
      }
    }, () => {
      if (LibraryVM.generation === generation && LibraryVM.loading === task) {
        LibraryVM.loading = null;
      }
    });
    return task;
  }

  private static async runLoad(generation: number): Promise<boolean> {
    try {
      const snapshot: LibrarySnapshot = await LibraryStore.load();
      if (generation !== LibraryVM.generation ||
        LibraryVM.state() !== LibraryState.LOADING) {
        return false;
      }
      // 两份数据都通过严格解码校验后才发布；任何坏数据都不能覆盖现有内容。
      BeanCodec.decodeList(snapshot.beans);
      const decodedLogs: CoffeeLog[] = CoffeeLogCodec.decodeList(snapshot.logs);
      if (generation !== LibraryVM.generation ||
        LibraryVM.state() !== LibraryState.LOADING) {
        return false;
      }
      // 复用本次严格解码结果建立记录日期索引，首屏读取无需再次解码同一 raw。
      LibraryVM.rememberLogIndex(snapshot.logs, decodedLogs);
      AppStorage.setOrCreate(BEAN_DATA_KEY, snapshot.beans);
      AppStorage.setOrCreate(COFFEE_LOG_DATA_KEY, snapshot.logs);
      LibraryVM.bumpRevision(BEAN_REVISION_KEY);
      LibraryVM.bumpRevision(COFFEE_LOG_REVISION_KEY);
      AppStorage.setOrCreate(LIBRARY_STATE_KEY, LibraryState.READY);
      return true;
    } catch (error) {
      if (generation === LibraryVM.generation) {
        AppStorage.setOrCreate(LIBRARY_STATE_KEY, LibraryState.FAILED);
      }
      return false;
    }
  }

  private static bumpRevision(key: string): void {
    const current: number | undefined = AppStorage.get<number>(key);
    const next: number = current === undefined || Number.isNaN(current) ? 1 : current + 1;
    AppStorage.setOrCreate(key, next);
  }

  private static enqueue(request: LibraryRequest): Promise<boolean> {
    if (LibraryVM.state() !== LibraryState.READY) {
      return Promise.resolve(false);
    }
    const run: Promise<boolean> = LibraryVM.commitTail.then((): Promise<boolean> => {
      return LibraryVM.execute(request);
    }, (): Promise<boolean> => {
      return LibraryVM.execute(request);
    });
    LibraryVM.commitTail = run.then((): void => {
    }, (): void => {
    });
    return run;
  }

  /** 豆子新增 / 更新；editing 显式限制只能新增或只能更新。 */
  static upsertBean(bean: Bean, editing?: boolean): Promise<boolean> {
    let mode: number = EDITING_UNSPECIFIED;
    if (editing === true) {
      mode = EDITING_UPDATE_ONLY;
    } else if (editing === false) {
      mode = EDITING_ADD_ONLY;
    }
    const baseBeanData: string = LibraryVM.readString(BEAN_DATA_KEY);
    return LibraryVM.enqueue(new LibraryRequest(OP_UPSERT_BEAN, bean, null, bean.id, 0, mode,
      baseBeanData));
  }

  static removeBean(beanId: string): Promise<boolean> {
    return LibraryVM.enqueue(new LibraryRequest(OP_REMOVE_BEAN, null, null, beanId, 0,
      EDITING_UNSPECIFIED, ''));
  }

  static deductBean(beanId: string, grams: number): Promise<boolean> {
    return LibraryVM.enqueue(new LibraryRequest(OP_DEDUCT_BEAN, null, null, beanId, grams,
      EDITING_UNSPECIFIED, ''));
  }

  static addLog(log: CoffeeLog): Promise<boolean> {
    return LibraryVM.enqueue(new LibraryRequest(OP_ADD_LOG, null, log, log.id, 0,
      EDITING_UNSPECIFIED, ''));
  }

  static updateLog(log: CoffeeLog): Promise<boolean> {
    return LibraryVM.enqueue(new LibraryRequest(OP_UPDATE_LOG, null, log, log.id, 0,
      EDITING_UNSPECIFIED, ''));
  }

  static removeLog(logId: string): Promise<boolean> {
    return LibraryVM.enqueue(new LibraryRequest(OP_REMOVE_LOG, null, null, logId, 0,
      EDITING_UNSPECIFIED, ''));
  }

  private static async execute(request: LibraryRequest): Promise<boolean> {
    if (LibraryVM.state() !== LibraryState.READY) {
      return false;
    }
    try {
      const rawBeans: string = LibraryVM.readString(BEAN_DATA_KEY);
      const rawLogs: string = LibraryVM.readString(COFFEE_LOG_DATA_KEY);
      let previousBeans: Bean[] = [];
      let previousLogs: CoffeeLog[] = [];
      try {
        previousBeans = BeanCodec.decodeList(rawBeans);
        previousLogs = CoffeeLogCodec.decodeList(rawLogs);
      } catch (error) {
        return false;
      }
      let nextBeans: Bean[] = previousBeans.slice();
      let nextLogs: CoffeeLog[] = previousLogs.slice();
      let applied: boolean = false;
      if (request.kind === OP_UPSERT_BEAN) {
        if (request.bean === null) {
          return false;
        }
        // 提交时捕获的 beanData 中该豆子若已与当前不同，说明被其它事务改变，拒绝旧对象覆盖。
        if (!LibraryVM.beanUnchangedSince(request.baseBeanData, previousBeans, request.id)) {
          return false;
        }
        applied = LibraryVM.applyBeanUpsert(nextBeans, request.bean, request.editing);
      } else if (request.kind === OP_REMOVE_BEAN) {
        const removeIndex: number = LibraryVM.beanIndex(nextBeans, request.id);
        if (removeIndex < 0) {
          return false;
        }
        nextBeans.splice(removeIndex, 1);
        applied = true;
      } else if (request.kind === OP_DEDUCT_BEAN) {
        applied = LibraryVM.deductFromBean(nextBeans, request.id, request.grams);
      } else if (request.kind === OP_ADD_LOG) {
        if (request.log === null) {
          return false;
        }
        applied = LibraryVM.applyLogAdd(nextBeans, nextLogs, request.log);
      } else if (request.kind === OP_UPDATE_LOG) {
        if (request.log === null) {
          return false;
        }
        applied = LibraryVM.applyLogUpdate(nextBeans, nextLogs, request.log);
      } else if (request.kind === OP_REMOVE_LOG) {
        const removeIndex: number = LibraryVM.logIndex(nextLogs, request.id);
        if (removeIndex < 0) {
          return false;
        }
        const removedLog: CoffeeLog = nextLogs[removeIndex];
        LibraryVM.refundBean(nextBeans, removedLog.beanId, removedLog.doseGrams);
        nextLogs.splice(removeIndex, 1);
        applied = true;
      }
      if (!applied) {
        return false;
      }

      let encodedBeans: string = '';
      let encodedLogs: string = '';
      let validatedLogs: CoffeeLog[] = [];
      try {
        encodedBeans = BeanCodec.encodeList(nextBeans);
        encodedLogs = CoffeeLogCodec.encodeList(nextLogs);
        // 提交前回读校验：编码必须能被严格解码，避免坏值落盘后下次加载失败。
        BeanCodec.decodeList(encodedBeans);
        validatedLogs = CoffeeLogCodec.decodeList(encodedLogs);
      } catch (error) {
        return false;
      }

      try {
        await LibraryStore.save(new LibrarySnapshot(encodedBeans, encodedLogs));
      } catch (error) {
        return false;
      }

      const beansChanged: boolean = encodedBeans !== rawBeans;
      const logsChanged: boolean = encodedLogs !== rawLogs;
      // 先完整发布两侧数据，再分别递增变化的版本，避免观察者看到半更新状态。
      if (beansChanged) {
        AppStorage.setOrCreate(BEAN_DATA_KEY, encodedBeans);
      }
      if (logsChanged) {
        AppStorage.setOrCreate(COFFEE_LOG_DATA_KEY, encodedLogs);
      }
      if (logsChanged || LibraryVM.cachedLogIndex === null ||
        LibraryVM.cachedLogRaw !== encodedLogs) {
        // 保存校验已严格解码记录编码，直接复用建立索引，记录页刷新无需二次解码。
        LibraryVM.rememberLogIndex(encodedLogs, validatedLogs);
      }
      if (beansChanged) {
        LibraryVM.bumpRevision(BEAN_REVISION_KEY);
      }
      if (logsChanged) {
        LibraryVM.bumpRevision(COFFEE_LOG_REVISION_KEY);
      }
      LibraryVM.cleanupUnusedImages(previousBeans, previousLogs, nextBeans, nextLogs);
      return true;
    } catch (error) {
      return false;
    }
  }

  private static readString(key: string): string {
    const value: string | undefined = AppStorage.get<string>(key);
    return value === undefined ? '' : value;
  }

  private static beanIndex(beans: Bean[], beanId: string): number {
    for (let index = 0; index < beans.length; index++) {
      if (beans[index].id === beanId) {
        return index;
      }
    }
    return -1;
  }

  private static logIndex(logs: CoffeeLog[], logId: string): number {
    for (let index = 0; index < logs.length; index++) {
      if (logs[index].id === logId) {
        return index;
      }
    }
    return -1;
  }

  /** 比较提交时与执行时同一豆子的完整状态；其它豆子的变化不影响本次编辑。 */
  private static beanUnchangedSince(baseBeanData: string, currentBeans: Bean[],
    beanId: string): boolean {
    let baseBeans: Bean[] = [];
    try {
      baseBeans = BeanCodec.decodeList(baseBeanData);
    } catch (error) {
      return false;
    }
    const baseIndex: number = LibraryVM.beanIndex(baseBeans, beanId);
    const currentIndex: number = LibraryVM.beanIndex(currentBeans, beanId);
    if (baseIndex < 0 && currentIndex < 0) {
      return true;
    }
    if (baseIndex < 0 || currentIndex < 0) {
      return false;
    }
    const baseOne: Bean[] = [baseBeans[baseIndex]];
    const currentOne: Bean[] = [currentBeans[currentIndex]];
    return BeanCodec.encodeList(baseOne) === BeanCodec.encodeList(currentOne);
  }

  private static applyBeanUpsert(beans: Bean[], bean: Bean, editing: number): boolean {
    if (bean.id.trim().length === 0) {
      return false;
    }
    const index: number = LibraryVM.beanIndex(beans, bean.id);
    if (editing === EDITING_ADD_ONLY) {
      if (index >= 0) {
        return false;
      }
      beans.push(bean);
      return true;
    }
    if (editing === EDITING_UPDATE_ONLY) {
      if (index < 0) {
        return false;
      }
      beans[index] = bean;
      return true;
    }
    if (index >= 0) {
      beans[index] = bean;
    } else {
      beans.push(bean);
    }
    return true;
  }

  /** 从存在豆子扣减正剂量；豆子不存在、剂量非有效正数或超扣都失败。 */
  private static deductFromBean(beans: Bean[], beanId: string, grams: number): boolean {
    if (beanId.length === 0 || !BeanAmount.isPositive(grams)) {
      return false;
    }
    const index: number = LibraryVM.beanIndex(beans, beanId);
    if (index < 0) {
      return false;
    }
    const bean: Bean = beans[index];
    const remain: number = BeanRules.remainOf(bean);
    if (BeanAmount.compare(grams, remain) > 0) {
      return false;
    }
    beans[index] = LibraryVM.withBeanRemain(bean,
      BeanAmount.subtract(remain, grams));
    return true;
  }

  /** 退还到存在豆子，且不超过整包克数；豆子不存在时跳过。 */
  private static refundBean(beans: Bean[], beanId: string, grams: number): void {
    if (beanId.length === 0 || !BeanAmount.isPositive(grams)) {
      return;
    }
    const index: number = LibraryVM.beanIndex(beans, beanId);
    if (index < 0) {
      return;
    }
    const bean: Bean = beans[index];
    const remain: number = BeanRules.remainOf(bean);
    let nextRemain: number = BeanAmount.add(remain, grams);
    if (BeanAmount.compare(nextRemain, bean.grams) > 0) {
      nextRemain = bean.grams;
    }
    beans[index] = LibraryVM.withBeanRemain(bean, nextRemain);
  }

  private static applyLogAdd(beans: Bean[], logs: CoffeeLog[], log: CoffeeLog): boolean {
    if (log.id.trim().length === 0) {
      return false;
    }
    if (LibraryVM.logIndex(logs, log.id) >= 0) {
      return false;
    }
    if (log.beanId.length > 0) {
      // 新建记录指定了豆子：豆子必须存在且使用豆量为有效正数，并实际扣减库存。
      if (LibraryVM.beanIndex(beans, log.beanId) < 0) {
        return false;
      }
      if (!BeanAmount.isPositive(log.doseGrams)) {
        return false;
      }
      if (!LibraryVM.deductFromBean(beans, log.beanId, log.doseGrams)) {
        return false;
      }
    }
    logs.push(log);
    return true;
  }

  private static applyLogUpdate(beans: Bean[], logs: CoffeeLog[], log: CoffeeLog): boolean {
    const index: number = LibraryVM.logIndex(logs, log.id);
    if (index < 0) {
      return false;
    }
    const previous: CoffeeLog = logs[index];
    const oldDose: number = BeanAmount.isPositive(previous.doseGrams)
      ? previous.doseGrams : 0;
    if (previous.beanId === log.beanId) {
      if (previous.beanId.length > 0) {
        const existingBeanIndex: number = LibraryVM.beanIndex(beans, previous.beanId);
        if (existingBeanIndex < 0) {
          // 原有关联的豆子已删除：保留历史原 id / 名称 / 用量，不扣退库存。
          logs[index] = LibraryVM.withPreservedHistoricalBean(log, previous);
          return true;
        }
        if (!BeanAmount.isPositive(log.doseGrams)) {
          return false;
        }
        const newDose: number = log.doseGrams;
        const delta: number = BeanAmount.subtract(newDose, oldDose);
        const compared: number = BeanAmount.compare(delta, 0);
        if (compared > 0) {
          if (!LibraryVM.deductFromBean(beans, previous.beanId, delta)) {
            return false;
          }
        } else if (compared < 0) {
          LibraryVM.refundBean(beans, previous.beanId,
            BeanAmount.subtract(0, delta));
        }
      }
    } else {
      // 换豆或解除关联：目标 beanId 非空时必须存在且使用豆量有效。
      if (log.beanId.length > 0) {
        const newBeanIndex: number = LibraryVM.beanIndex(beans, log.beanId);
        if (newBeanIndex < 0) {
          return false;
        }
        if (!BeanAmount.isPositive(log.doseGrams)) {
          return false;
        }
        const newBean: Bean = beans[newBeanIndex];
        if (BeanAmount.compare(log.doseGrams, BeanRules.remainOf(newBean)) > 0) {
          return false;
        }
      }
      if (previous.beanId.length > 0 && oldDose > 0) {
        LibraryVM.refundBean(beans, previous.beanId, oldDose);
      }
      if (log.beanId.length > 0) {
        if (!LibraryVM.deductFromBean(beans, log.beanId, log.doseGrams)) {
          return false;
        }
      }
    }
    logs[index] = log;
    return true;
  }

  private static withPreservedHistoricalBean(log: CoffeeLog, previous: CoffeeLog): CoffeeLog {
    return new CoffeeLog(log.id, log.date, previous.beanId, previous.beanName,
      previous.doseGrams, log.caffeineMg, log.sugarG, log.caloriesKcal, log.time,
      log.drinkName, log.category, log.volumeMl, log.volumeUnit, log.temperature, log.cost,
      log.rating, log.note, log.template, log.imageUri, log.imageScale);
  }

  private static withBeanRemain(bean: Bean, remain: number): Bean {
    return new Bean(bean.id, bean.name, bean.grams, remain, bean.price, bean.origin,
      bean.roast, bean.estate, bean.processes, bean.variety, bean.altitude, bean.roastDate,
      bean.flavors, bean.category, bean.composition, bean.restDays, bean.peakDays, bean.imageUri,
      bean.roaster, bean.blendComponents, bean.storageOpened, bean.storageRefrigerated,
      bean.storageEvents, bean.doseGrams, bean.yieldGrams, bean.extractionSeconds, bean.waterTempC,
      bean.grinderSetting, bean.flowRate);
  }

  private static collectImages(beans: Bean[], logs: CoffeeLog[]): Set<string> {
    const result: Set<string> = new Set<string>();
    for (let index = 0; index < beans.length; index++) {
      const uri: string = beans[index].imageUri;
      if (uri.length > 0) {
        result.add(uri);
      }
    }
    for (let index = 0; index < logs.length; index++) {
      const uri: string = logs[index].imageUri;
      if (uri.length > 0) {
        result.add(uri);
      }
    }
    return result;
  }

  /** 仅清理曾出现在提交前、提交后已无任何豆子或记录引用的旧图；清理异常不影响成功。 */
  private static cleanupUnusedImages(previousBeans: Bean[], previousLogs: CoffeeLog[],
    nextBeans: Bean[], nextLogs: CoffeeLog[]): void {
    try {
      const previousImages: Set<string> = LibraryVM.collectImages(previousBeans, previousLogs);
      const nextImages: Set<string> = LibraryVM.collectImages(nextBeans, nextLogs);
      previousImages.forEach((uri: string) => {
        if (!nextImages.has(uri)) {
          try {
            StickerImageService.remove(uri);
          } catch (error) {
            // 图片清理失败不回滚已成功保存的数据。
          }
        }
      });
    } catch (error) {
      // 收集引用异常同样不影响提交成功结果。
    }
  }
}
