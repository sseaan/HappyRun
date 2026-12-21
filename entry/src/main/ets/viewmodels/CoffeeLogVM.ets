import { BeanRules } from '../domain/bean';
import { CoffeeLog, IntakeTotals } from '../domain/coffee-log';
import { CoffeeLogDaySummary, CoffeeLogIndexReader } from '../domain/coffee-log-index';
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
 * 同一份 raw 只由 LibraryVM 解码一次并构建 domain/coffee-log-index 的日期索引；
 * 加载/保存成功后复用其严格校验时解码的记录，避免首屏与保存后二次解码。
 * 所有对外返回的记录、汇总与记录数组均为独立副本。
 */
export class CoffeeLogVM {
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

  /** 唯一索引缓存在 LibraryVM：本 VM 不重复缓存，仅转交只提供副本查询的接口。 */
  private static readOnlyIndex(): CoffeeLogIndexReader {
    return LibraryVM.logIndexForRaw(CoffeeLogVM.raw());
  }

  static logs(): CoffeeLog[] {
    return CoffeeLogVM.readOnlyIndex().logs();
  }

  static find(logId: string): CoffeeLog | null {
    return CoffeeLogVM.readOnlyIndex().find(logId);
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

  /** 某日记录副本：时间倒序（空时间在后），同时间保持原始顺序。 */
  static forDate(date: string): CoffeeLog[] {
    return CoffeeLogVM.readOnlyIndex().forDate(date);
  }

  /** 闭区间日期（`YYYY-MM-DD` 可直接按字符串比较）记录副本，仅取命中日期。 */
  static between(start: string, end: string): CoffeeLog[] {
    return CoffeeLogVM.readOnlyIndex().between(start, end);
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
    return CoffeeLogVM.readOnlyIndex().totalForDate(date);
  }

  /** 单日汇总：totals / 首末杯时间 / 最新有图贴纸（sticker 为独立副本）。 */
  static daySummary(date: string): CoffeeLogDaySummary {
    return CoffeeLogVM.readOnlyIndex().daySummary(date);
  }

  static hasLog(date: string): boolean {
    return CoffeeLogVM.readOnlyIndex().hasLog(date);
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
