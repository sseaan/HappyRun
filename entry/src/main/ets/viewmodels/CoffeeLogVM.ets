import { BeanRules } from '../domain/bean';
import { CoffeeLog, CoffeeLogRules, IntakeTotals } from '../domain/coffee-log';
import { StickerImageService } from '../services/sticker-image';
import { StorageService } from '../services/storage';
import { BeanVM } from './BeanVM';

export class CoffeeLogKeys {
  static readonly DATA: string = 'coffeeLogData';
  /** 每次增删自增，供记录页判断是否需要整体重建。 */
  static readonly REVISION: string = 'coffeeLogRevision';
}

/**
 * 咖啡摄入记录 ViewModel。
 *
 * 编码：基础 8 个字段 + 饮品/容量/评分等扩展字段（共 18 个）+ 照片贴纸 2 个字段（共 20 个），
 * 用 `|` 分隔；文本经 encodeURIComponent。旧记录缺少字段时按默认值解码。新增记录关联豆子时按粉量扣减豆仓剩余，删除时退回。
 */
export class CoffeeLogVM {
  private static readonly FIELD_COUNT: number = 8;
  private static readonly FULL_FIELD_COUNT: number = 18;
  private static readonly STICKER_FIELD_COUNT: number = 20;

  static init(): void {
    if (AppStorage.get<string>(CoffeeLogKeys.DATA) === undefined) {
      AppStorage.setOrCreate(CoffeeLogKeys.DATA, '');
    }
    if (AppStorage.get<number>(CoffeeLogKeys.REVISION) === undefined) {
      AppStorage.setOrCreate(CoffeeLogKeys.REVISION, 0);
    }
  }

  static async load(): Promise<void> {
    const stored: string | null = await StorageService.loadCoffeeLogs();
    if (stored !== null) {
      AppStorage.setOrCreate(CoffeeLogKeys.DATA, stored);
    }
  }

  static restore(encoded: string): void {
    AppStorage.setOrCreate(CoffeeLogKeys.DATA, encoded);
  }

  private static raw(): string {
    const value: string | undefined = AppStorage.get<string>(CoffeeLogKeys.DATA);
    return value === undefined ? '' : value;
  }

  private static encodeText(value: string): string {
    return encodeURIComponent(value);
  }

  private static decodeText(value: string): string {
    try {
      return decodeURIComponent(value);
    } catch (error) {
      return value;
    }
  }

  private static numberOr(value: string, fallback: number): number {
    const parsed: number = Number(value);
    return Number.isNaN(parsed) ? fallback : parsed;
  }

  private static encodeList(list: CoffeeLog[]): string {
    const records: string[] = [];
    for (let index = 0; index < list.length; index++) {
      const log: CoffeeLog = list[index];
      const fields: string[] = [
        CoffeeLogVM.encodeText(log.id),
        CoffeeLogVM.encodeText(log.date),
        CoffeeLogVM.encodeText(log.beanId),
        CoffeeLogVM.encodeText(log.beanName),
        log.doseGrams.toString(),
        log.caffeineMg.toString(),
        log.sugarG.toString(),
        log.caloriesKcal.toString(),
        CoffeeLogVM.encodeText(log.time),
        CoffeeLogVM.encodeText(log.drinkName),
        log.category.toString(),
        log.volumeMl.toString(),
        log.volumeUnit.toString(),
        log.temperature.toString(),
        log.cost.toString(),
        log.rating.toString(),
        CoffeeLogVM.encodeText(log.note),
        log.template ? '1' : '0',
        CoffeeLogVM.encodeText(log.imageUri),
        log.imageScale.toString()
      ];
      records.push(fields.join('|'));
    }
    return records.join(';');
  }

  private static decodeList(encoded: string): CoffeeLog[] {
    const list: CoffeeLog[] = [];
    if (encoded.length === 0) {
      return list;
    }
    try {
      const records: string[] = encoded.split(';');
      for (let index = 0; index < records.length; index++) {
        const fields: string[] = records[index].split('|');
        if (fields.length < CoffeeLogVM.FIELD_COUNT) {
          continue;
        }
        const beanName: string = CoffeeLogVM.decodeText(fields[3]);
        const full: boolean = fields.length >= CoffeeLogVM.FULL_FIELD_COUNT;
        const sticker: boolean = fields.length >= CoffeeLogVM.STICKER_FIELD_COUNT;
        const drinkName: string = full ? CoffeeLogVM.decodeText(fields[9]) : '';
        const category: number = full ? CoffeeLogVM.numberOr(fields[10], -1) : -1;
        const volumeMl: number = full ? CoffeeLogVM.numberOr(fields[11], 0) : 0;
        const volumeUnit: number = full ? CoffeeLogVM.numberOr(fields[12], 0) : 0;
        const temperature: number = full ? CoffeeLogVM.numberOr(fields[13], 0) : 0;
        const cost: number = full ? CoffeeLogVM.numberOr(fields[14], 0) : 0;
        const rating: number = full ? CoffeeLogVM.numberOr(fields[15], 0) : 0;
        list.push(new CoffeeLog(
          CoffeeLogVM.decodeText(fields[0]),
          CoffeeLogVM.decodeText(fields[1]),
          CoffeeLogVM.decodeText(fields[2]),
          beanName,
          Number(fields[4]),
          Number(fields[5]),
          Number(fields[6]),
          Number(fields[7]),
          full ? CoffeeLogVM.decodeText(fields[8]) : '',
          drinkName.length > 0 ? drinkName : beanName,
          category,
          volumeMl,
          volumeUnit,
          temperature,
          cost,
          rating,
          full ? CoffeeLogVM.decodeText(fields[16]) : '',
          full && fields[17] === '1',
          sticker ? CoffeeLogVM.decodeText(fields[18]) : '',
          sticker ? CoffeeLogRules.clampStickerScale(CoffeeLogVM.numberOr(fields[19], 1)) : 1
        ));
      }
    } catch (error) {
      return [];
    }
    return list;
  }

  static logs(): CoffeeLog[] {
    return CoffeeLogVM.decodeList(CoffeeLogVM.raw());
  }

  static find(logId: string): CoffeeLog | null {
    const list: CoffeeLog[] = CoffeeLogVM.logs();
    for (let index = 0; index < list.length; index++) {
      if (list[index].id === logId) {
        return list[index];
      }
    }
    return null;
  }

  /** 新建记录的 id（图片文件名复用同一 id）。 */
  static newId(): string {
    return `${Date.now()}`;
  }

  private static persist(list: CoffeeLog[]): void {
    const encoded: string = CoffeeLogVM.encodeList(list);
    AppStorage.setOrCreate(CoffeeLogKeys.DATA, encoded);
    const revision: number | undefined = AppStorage.get<number>(CoffeeLogKeys.REVISION);
    AppStorage.setOrCreate(CoffeeLogKeys.REVISION, (revision === undefined ? 0 : revision) + 1);
    StorageService.saveCoffeeLogs(encoded).catch(() => {
    });
  }

  /** 新增记录；关联豆子时按粉量扣减剩余。 */
  static add(log: CoffeeLog): void {
    const list: CoffeeLog[] = CoffeeLogVM.logs();
    list.push(log);
    CoffeeLogVM.persist(list);
    if (log.beanId.length > 0 && log.doseGrams > 0) {
      BeanVM.deduct(log.beanId, log.doseGrams);
    }
  }

  /**
   * 更新记录；按新旧记录的豆子与豆量差异调整库存。
   *
   * 同豆：只补扣/退回差值；换豆：退回旧豆、扣减新豆。
   * 这样编辑记录不会重复扣减，也不会漏退。
   */
  static update(log: CoffeeLog): boolean {
    const list: CoffeeLog[] = CoffeeLogVM.logs();
    let previous: CoffeeLog | null = null;
    let found: boolean = false;
    for (let index = 0; index < list.length; index++) {
      if (list[index].id === log.id) {
        previous = list[index];
        list[index] = log;
        found = true;
        break;
      }
    }
    if (!found || previous === null) {
      return false;
    }
    CoffeeLogVM.persist(list);
    CoffeeLogVM.adjustStock(previous, log);
    return true;
  }

  private static adjustStock(previous: CoffeeLog, next: CoffeeLog): void {
    const oldDose: number = previous.doseGrams > 0 ? previous.doseGrams : 0;
    const newDose: number = next.doseGrams > 0 ? next.doseGrams : 0;
    if (previous.beanId === next.beanId) {
      if (previous.beanId.length === 0) {
        return;
      }
      const delta: number = newDose - oldDose;
      if (delta > 0) {
        BeanVM.deduct(previous.beanId, delta);
      } else if (delta < 0) {
        BeanVM.restoreRemain(previous.beanId, -delta);
      }
      return;
    }
    if (previous.beanId.length > 0 && oldDose > 0) {
      BeanVM.restoreRemain(previous.beanId, oldDose);
    }
    if (next.beanId.length > 0 && newDose > 0) {
      BeanVM.deduct(next.beanId, newDose);
    }
  }

  /** 删除记录；退还关联豆子的粉量。 */
  static remove(logId: string): boolean {
    const list: CoffeeLog[] = CoffeeLogVM.logs();
    const next: CoffeeLog[] = [];
    let removed: CoffeeLog | null = null;
    for (let index = 0; index < list.length; index++) {
      if (list[index].id === logId) {
        removed = list[index];
      } else {
        next.push(list[index]);
      }
    }
    if (removed === null) {
      return false;
    }
    CoffeeLogVM.persist(next);
    if (removed.beanId.length > 0 && removed.doseGrams > 0) {
      BeanVM.restoreRemain(removed.beanId, removed.doseGrams);
    }
    if (removed.imageUri.length > 0) {
      StickerImageService.remove(removed.imageUri);
    }
    return true;
  }

  /** 新记录在前（日期 + 时间倒序）。 */
  private static sortDesc(list: CoffeeLog[]): CoffeeLog[] {
    list.sort((a: CoffeeLog, b: CoffeeLog) => {
      const left: string = `${b.date} ${b.time}`;
      const right: string = `${a.date} ${a.time}`;
      return left.localeCompare(right);
    });
    return list;
  }

  static forDate(date: string): CoffeeLog[] {
    const all: CoffeeLog[] = CoffeeLogVM.logs();
    const result: CoffeeLog[] = [];
    for (let index = 0; index < all.length; index++) {
      if (all[index].date === date) {
        result.push(all[index]);
      }
    }
    return CoffeeLogVM.sortDesc(result);
  }

  /** 闭区间日期（`YYYY-MM-DD` 可直接按字符串比较）。 */
  static between(start: string, end: string): CoffeeLog[] {
    const all: CoffeeLog[] = CoffeeLogVM.logs();
    const result: CoffeeLog[] = [];
    for (let index = 0; index < all.length; index++) {
      const date: string = all[index].date;
      if (date >= start && date <= end) {
        result.push(all[index]);
      }
    }
    return CoffeeLogVM.sortDesc(result);
  }

  static totalOf(list: CoffeeLog[]): IntakeTotals {
    let caffeine: number = 0;
    let sugar: number = 0;
    let calories: number = 0;
    for (let index = 0; index < list.length; index++) {
      caffeine += list[index].caffeineMg;
      sugar += list[index].sugarG;
      calories += list[index].caloriesKcal;
    }
    return new IntakeTotals(caffeine, sugar, calories, list.length);
  }

  static totalForDate(date: string): IntakeTotals {
    return CoffeeLogVM.totalOf(CoffeeLogVM.forDate(date));
  }

  static hasLog(date: string): boolean {
    const all: CoffeeLog[] = CoffeeLogVM.logs();
    for (let index = 0; index < all.length; index++) {
      if (all[index].date === date) {
        return true;
      }
    }
    return false;
  }

  static today(): string {
    return BeanRules.todayKey();
  }

  static percent(value: number, limit: number): number {
    if (limit <= 0) {
      return 0;
    }
    return Math.min(100, Math.max(0, Math.round(value * 100 / limit)));
  }
}
