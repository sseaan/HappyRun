import { BeanRules } from '../domain/bean';
import { CoffeeLog, IntakeTotals } from '../domain/coffee-log';
import { CoffeeLogCodec } from '../domain/library-codec';
import { LibraryVM } from './LibraryVM';

export class CoffeeLogKeys {
  static readonly DATA: string = 'coffeeLogData';
  /** 每次增删自增，供记录页判断是否需要整体重建。 */
  static readonly REVISION: string = 'coffeeLogRevision';
}

/**
 * 咖啡摄入记录 ViewModel。
 *
 * 编解码统一由 domain/library-codec 的 CoffeeLogCodec 提供；记录与豆仓库存
 * 通过 LibraryVM 串行原子提交，失败不会修改内存或提前清理图片。
 * 内部汇总复用已校验的只读缓存，所有对外返回的记录与数组均为独立副本。
 */
export class CoffeeLogVM {
  private static cachedRaw: string = '';
  private static cachedLogs: CoffeeLog[] = [];

  static init(): void {
    if (AppStorage.get<string>(CoffeeLogKeys.DATA) === undefined) {
      AppStorage.setOrCreate(CoffeeLogKeys.DATA, '');
    }
    if (AppStorage.get<number>(CoffeeLogKeys.REVISION) === undefined) {
      AppStorage.setOrCreate(CoffeeLogKeys.REVISION, 0);
    }
    LibraryVM.init();
  }

  private static raw(): string {
    const value: string | undefined = AppStorage.get<string>(CoffeeLogKeys.DATA);
    return value === undefined ? '' : value;
  }

  /** 内部只读缓存：调用方只能读取，不得修改对象或其字段，也不得对外返回。 */
  private static readOnlyLogs(): CoffeeLog[] {
    const raw: string = CoffeeLogVM.raw();
    if (CoffeeLogVM.cachedRaw === raw) {
      return CoffeeLogVM.cachedLogs;
    }
    try {
      const decoded: CoffeeLog[] = CoffeeLogCodec.decodeList(raw);
      CoffeeLogVM.cachedRaw = raw;
      CoffeeLogVM.cachedLogs = decoded;
      return decoded;
    } catch (error) {
      return [];
    }
  }

  private static cloneLog(log: CoffeeLog): CoffeeLog {
    return new CoffeeLog(log.id, log.date, log.beanId, log.beanName, log.doseGrams,
      log.caffeineMg, log.sugarG, log.caloriesKcal, log.time, log.drinkName, log.category,
      log.volumeMl, log.volumeUnit, log.temperature, log.cost, log.rating, log.note,
      log.template, log.imageUri, log.imageScale);
  }

  static logs(): CoffeeLog[] {
    const source: CoffeeLog[] = CoffeeLogVM.readOnlyLogs();
    const result: CoffeeLog[] = [];
    for (let index = 0; index < source.length; index++) {
      result.push(CoffeeLogVM.cloneLog(source[index]));
    }
    return result;
  }

  static find(logId: string): CoffeeLog | null {
    const list: CoffeeLog[] = CoffeeLogVM.readOnlyLogs();
    for (let index = 0; index < list.length; index++) {
      if (list[index].id === logId) {
        return CoffeeLogVM.cloneLog(list[index]);
      }
    }
    return null;
  }

  /** 新建记录的 id（图片文件名复用同一 id）。 */
  static newId(): string {
    return `${Date.now()}`;
  }

  /** 新增记录；关联豆子必须存在且使用豆量有效，并扣减剩余；未关联不调库存。 */
  static add(log: CoffeeLog): Promise<boolean> {
    return LibraryVM.addLog(log);
  }

  /**
   * 更新记录；同豆按新旧豆量差额调整，换豆先退旧豆再扣新豆。
   * 已被删除的豆子保留历史 id / 名称 / 用量，不触发库存扣退。
   */
  static update(log: CoffeeLog): Promise<boolean> {
    return LibraryVM.updateLog(log);
  }

  /** 删除记录；关联豆子存在时退还粉量，成功后由 LibraryVM 清理无引用旧图。 */
  static remove(logId: string): Promise<boolean> {
    return LibraryVM.removeLog(logId);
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

  private static dateLogs(date: string): CoffeeLog[] {
    const all: CoffeeLog[] = CoffeeLogVM.readOnlyLogs();
    const result: CoffeeLog[] = [];
    for (let index = 0; index < all.length; index++) {
      if (all[index].date === date) {
        result.push(all[index]);
      }
    }
    return CoffeeLogVM.sortDesc(result);
  }

  static forDate(date: string): CoffeeLog[] {
    const source: CoffeeLog[] = CoffeeLogVM.dateLogs(date);
    const result: CoffeeLog[] = [];
    for (let index = 0; index < source.length; index++) {
      result.push(CoffeeLogVM.cloneLog(source[index]));
    }
    return result;
  }

  /** 闭区间日期（`YYYY-MM-DD` 可直接按字符串比较）。 */
  static between(start: string, end: string): CoffeeLog[] {
    const all: CoffeeLog[] = CoffeeLogVM.readOnlyLogs();
    const result: CoffeeLog[] = [];
    for (let index = 0; index < all.length; index++) {
      const date: string = all[index].date;
      if (date >= start && date <= end) {
        result.push(CoffeeLogVM.cloneLog(all[index]));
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
    const logs: CoffeeLog[] = CoffeeLogVM.dateLogs(date);
    return CoffeeLogVM.totalOf(logs);
  }

  static hasLog(date: string): boolean {
    const all: CoffeeLog[] = CoffeeLogVM.readOnlyLogs();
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
