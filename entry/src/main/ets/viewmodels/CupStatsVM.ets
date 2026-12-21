import { CupStatsCodec, CupStatsIndex } from '../domain/cup-stats';
import { WorkMode } from '../domain/device-state';
import { StorageService } from '../services/storage';

/** 一天一杯的计数记录（本地持久化，编码为 `YYYY-MM-DD=n;...`）。 */
export class CupBucket {
  readonly label: string;
  readonly count: number;

  constructor(label: string, count: number) {
    this.label = label;
    this.count = count;
  }
}

export class CupStatsKeys {
  static readonly DATA: string = 'cupStatsData';
}

/**
 * 健康管理 · 杯数统计（用户追加需求：健康管理即杯数统计）。
 *
 * 规则（C 级决策）：
 * - 每完成一次「加热萃取」或「仅萃取」计 1 杯，「仅加热」不计；
 * - 手动停止、断连不计；
 * - 数据本地持久化。
 */
export class CupStatsVM {
  private static cachedEncoded: string = '';
  private static cachedIndex: CupStatsIndex | null = null;

  static init(): void {
    if (AppStorage.get<string>(CupStatsKeys.DATA) === undefined) {
      AppStorage.setOrCreate(CupStatsKeys.DATA, '');
    }
  }

  static async load(): Promise<void> {
    const stored: string | null = await StorageService.loadCupStats();
    if (stored !== null) {
      AppStorage.setOrCreate(CupStatsKeys.DATA, stored);
    }
  }

  private static raw(): string {
    const value: string | undefined = AppStorage.get<string>(CupStatsKeys.DATA);
    return value === undefined ? '' : value;
  }

  /** 同版本数据复用索引；AppStorage 被 load/清除/外部改写后按原串变化自动失效。 */
  private static index(): CupStatsIndex {
    const encoded: string = CupStatsVM.raw();
    const cached: CupStatsIndex | null = CupStatsVM.cachedIndex;
    if (cached !== null && CupStatsVM.cachedEncoded === encoded) {
      return cached;
    }
    const parsed: CupStatsIndex = CupStatsCodec.parse(encoded);
    CupStatsVM.cachedEncoded = encoded;
    CupStatsVM.cachedIndex = parsed;
    return parsed;
  }

  private static pad(value: number): string {
    return value < 10 ? `0${value}` : `${value}`;
  }

  private static dayKey(date: Date): string {
    return `${date.getFullYear()}-${CupStatsVM.pad(date.getMonth() + 1)}-${CupStatsVM.pad(date.getDate())}`;
  }

  /** 一次运行完成时调用（仅萃取类模式计数）。 */
  static recordCompletedRun(mode: number): void {
    if (mode === WorkMode.HOT_WATER) {
      return;
    }
    const today: string = CupStatsVM.dayKey(new Date());
    const current: number = CupStatsVM.index().countOn(today);
    const next: string = CupStatsCodec.put(CupStatsVM.raw(), today, current + 1);
    AppStorage.setOrCreate(CupStatsKeys.DATA, next);
    StorageService.saveCupStats(next).catch(() => {
    });
  }

  static totalCount(): number {
    return CupStatsVM.index().total;
  }

  /** 指定偏移月的每日桶（offset=0 当月；标签只给 1、6、11… 与最后一天）。 */
  static bucketsForMonth(offset: number): CupBucket[] {
    const now: Date = new Date();
    const first: Date = new Date(now.getFullYear(), now.getMonth() + offset, 1);
    const year: number = first.getFullYear();
    const month: number = first.getMonth();
    const days: number = new Date(year, month + 1, 0).getDate();
    const prefix: string = `${year}-${CupStatsVM.pad(month + 1)}-`;
    const index: CupStatsIndex = CupStatsVM.index();
    const list: CupBucket[] = [];
    for (let day = 1; day <= days; day++) {
      const key: string = `${prefix}${CupStatsVM.pad(day)}`;
      const showLabel: boolean = day === 1 || day % 5 === 1 || day === days;
      list.push(new CupBucket(showLabel ? day.toString() : '', index.countOn(key)));
    }
    return list;
  }

  static monthLabel(offset: number): string {
    const now: Date = new Date();
    const date: Date = new Date(now.getFullYear(), now.getMonth() + offset, 1);
    return `${date.getFullYear()}-${CupStatsVM.pad(date.getMonth() + 1)}`;
  }

  /** 周一为一周起点。 */
  static weekStart(offset: number): Date {
    const now: Date = new Date();
    const weekday: number = (now.getDay() + 6) % 7;
    return new Date(now.getFullYear(), now.getMonth(), now.getDate() - weekday + offset * 7);
  }

  static bucketsForWeek(offset: number): CupBucket[] {
    const start: Date = CupStatsVM.weekStart(offset);
    const cursor: Date = new Date(start.getFullYear(), start.getMonth(), start.getDate());
    const index: CupStatsIndex = CupStatsVM.index();
    const list: CupBucket[] = [];
    for (let day = 0; day < 7; day++) {
      if (day > 0) {
        cursor.setDate(cursor.getDate() + 1);
      }
      const key: string = CupStatsVM.dayKey(cursor);
      list.push(new CupBucket(`${cursor.getMonth() + 1}/${cursor.getDate()}`, index.countOn(key)));
    }
    return list;
  }

  static weekLabel(offset: number): string {
    const start: Date = CupStatsVM.weekStart(offset);
    const end: Date = new Date(start.getFullYear(), start.getMonth(), start.getDate() + 6);
    return `${start.getMonth() + 1}/${start.getDate()} - ${end.getMonth() + 1}/${end.getDate()}`;
  }

  static bucketsForYear(offset: number): CupBucket[] {
    const year: number = new Date().getFullYear() + offset;
    const index: CupStatsIndex = CupStatsVM.index();
    const list: CupBucket[] = [];
    for (let month = 1; month <= 12; month++) {
      list.push(new CupBucket(month.toString(), index.countInMonth(year, month)));
    }
    return list;
  }

  static yearLabel(offset: number): string {
    return (new Date().getFullYear() + offset).toString();
  }

  static totalOf(buckets: CupBucket[]): number {
    let total: number = 0;
    for (let index = 0; index < buckets.length; index++) {
      total += buckets[index].count;
    }
    return total;
  }
}
