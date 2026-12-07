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

  private static countOf(encoded: string, key: string): number {
    const segments: string[] = encoded.length === 0 ? [] : encoded.split(';');
    for (let index = 0; index < segments.length; index++) {
      const pair: string[] = segments[index].split('=');
      if (pair.length === 2 && pair[0] === key) {
        return Number(pair[1]);
      }
    }
    return 0;
  }

  private static put(encoded: string, key: string, count: number): string {
    const segments: string[] = encoded.length === 0 ? [] : encoded.split(';');
    const next: string[] = [];
    let replaced: boolean = false;
    for (let index = 0; index < segments.length; index++) {
      const pair: string[] = segments[index].split('=');
      if (pair.length === 2 && pair[0] === key) {
        next.push(`${key}=${count}`);
        replaced = true;
      } else if (segments[index].length > 0) {
        next.push(segments[index]);
      }
    }
    if (!replaced) {
      next.push(`${key}=${count}`);
    }
    return next.join(';');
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
    const next: string = CupStatsVM.put(CupStatsVM.raw(), today, CupStatsVM.countOf(CupStatsVM.raw(), today) + 1);
    AppStorage.setOrCreate(CupStatsKeys.DATA, next);
    StorageService.saveCupStats(next).catch(() => {
    });
  }

  static totalCount(): number {
    const encoded: string = CupStatsVM.raw();
    if (encoded.length === 0) {
      return 0;
    }
    const segments: string[] = encoded.split(';');
    let total: number = 0;
    for (let index = 0; index < segments.length; index++) {
      const pair: string[] = segments[index].split('=');
      if (pair.length === 2) {
        total += Number(pair[1]);
      }
    }
    return total;
  }



  /** 指定偏移月的每日桶（offset=0 当月；标签只给 1、6、11… 与最后一天）。 */
  static bucketsForMonth(offset: number): CupBucket[] {
    const now: Date = new Date();
    const first: Date = new Date(now.getFullYear(), now.getMonth() + offset, 1);
    const year: number = first.getFullYear();
    const month: number = first.getMonth();
    const days: number = new Date(year, month + 1, 0).getDate();
    const prefix: string = `${year}-${CupStatsVM.pad(month + 1)}-`;
    const encoded: string = CupStatsVM.raw();
    const list: CupBucket[] = [];
    for (let day = 1; day <= days; day++) {
      const key: string = `${prefix}${CupStatsVM.pad(day)}`;
      const showLabel: boolean = day === 1 || day % 5 === 1 || day === days;
      list.push(new CupBucket(showLabel ? day.toString() : '', CupStatsVM.countOf(encoded, key)));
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
    const encoded: string = CupStatsVM.raw();
    const list: CupBucket[] = [];
    for (let index = 0; index < 7; index++) {
      const date: Date = new Date(start.getFullYear(), start.getMonth(), start.getDate() + index);
      const key: string = CupStatsVM.dayKey(date);
      list.push(new CupBucket(`${date.getMonth() + 1}/${date.getDate()}`, CupStatsVM.countOf(encoded, key)));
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
    const encoded: string = CupStatsVM.raw();
    const list: CupBucket[] = [];
    for (let month = 1; month <= 12; month++) {
      const prefix: string = `${year}-${CupStatsVM.pad(month)}`;
      let count: number = 0;
      if (encoded.length > 0) {
        const segments: string[] = encoded.split(';');
        for (let index = 0; index < segments.length; index++) {
          const pair: string[] = segments[index].split('=');
          if (pair.length === 2 && pair[0].startsWith(prefix)) {
            count += Number(pair[1]);
          }
        }
      }
      list.push(new CupBucket(month.toString(), count));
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
