import { CoffeeLog, IntakeTotals } from './coffee-log';

/** 单日汇总快照：totals / 首末杯时间 / 当天最晚一条带照片贴纸的记录副本。 */
export class CoffeeLogDaySummary {
  readonly totals: IntakeTotals;
  readonly firstCup: string;
  readonly lastCup: string;
  readonly sticker: CoffeeLog | null;

  constructor(totals: IntakeTotals, firstCup: string, lastCup: string,
    sticker: CoffeeLog | null) {
    this.totals = totals;
    this.firstCup = firstCup;
    this.lastCup = lastCup;
    this.sticker = sticker;
  }
}

function cloneLog(log: CoffeeLog): CoffeeLog {
  return new CoffeeLog(
    log.id, log.date, log.beanId, log.beanName, log.doseGrams, log.caffeineMg, log.sugarG,
    log.caloriesKcal, log.time, log.drinkName, log.category, log.volumeMl, log.volumeUnit,
    log.temperature, log.cost, log.rating, log.note, log.template, log.imageUri, log.imageScale
  );
}

/**
 * 单日桶：保留原始顺序下标与汇总，需要列表时再按时间倒序稳定排序（不触碰源数组）。
 */
class CoffeeLogDayBucket {
  readonly indices: number[] = [];
  caffeineMg: number = 0;
  sugarG: number = 0;
  caloriesKcal: number = 0;
  firstCup: string = '';
  lastCup: string = '';
  sticker: CoffeeLog | null = null;
  sorted: boolean = false;
}

/** 只读查询接口：所有返回的记录、汇总与数组均为独立副本，不暴露内部缓存。 */
export interface CoffeeLogIndexReader {
  logs(): CoffeeLog[];
  find(logId: string): CoffeeLog | null;
  forDate(date: string): CoffeeLog[];
  between(start: string, end: string): CoffeeLog[];
  hasLog(date: string): boolean;
  daySummary(date: string): CoffeeLogDaySummary;
  totalForDate(date: string): IntakeTotals;
}

/**
 * 咖啡记录日期索引。
 *
 * 由严格解码后的记录一次构建：按日期分组、累计摄入合计、记录首末杯时间与
 * 当天最晚有图记录；原始记录数组与顺序保持不变。日期标记 / 当日汇总查询
 * 仅查索引；按月范围查询二分定位命中的日期桶。所有对外返回的记录均为独立副本。
 */
export class CoffeeLogIndex implements CoffeeLogIndexReader {
  private readonly source: CoffeeLog[];
  private readonly days: Map<string, CoffeeLogDayBucket> = new Map<string, CoffeeLogDayBucket>();
  private sortedDates: string[] | null = null;

  constructor(logs: CoffeeLog[]) {
    // 调用方传入刚解码且不再修改的数组；索引只读它，不对外暴露内部对象。
    this.source = logs;
    for (let index = 0; index < logs.length; index++) {
      const log: CoffeeLog = logs[index];
      let bucket: CoffeeLogDayBucket | undefined = this.days.get(log.date);
      if (bucket === undefined) {
        bucket = new CoffeeLogDayBucket();
        this.days.set(log.date, bucket);
      }
      bucket.indices.push(index);
      bucket.caffeineMg += log.caffeineMg;
      bucket.sugarG += log.sugarG;
      bucket.caloriesKcal += log.caloriesKcal;
      const time: string = log.time;
      if (time.length > 0) {
        if (bucket.firstCup.length === 0 || time < bucket.firstCup) {
          bucket.firstCup = time;
        }
        if (bucket.lastCup.length === 0 || time > bucket.lastCup) {
          bucket.lastCup = time;
        }
      }
      if (log.imageUri.length > 0 &&
        (bucket.sticker === null || time > bucket.sticker.time)) {
        bucket.sticker = log;
      }
    }
  }

  /** 原始记录副本（保持解码顺序）。 */
  logs(): CoffeeLog[] {
    const result: CoffeeLog[] = [];
    for (let index = 0; index < this.source.length; index++) {
      result.push(cloneLog(this.source[index]));
    }
    return result;
  }

  find(logId: string): CoffeeLog | null {
    for (let index = 0; index < this.source.length; index++) {
      if (this.source[index].id === logId) {
        return cloneLog(this.source[index]);
      }
    }
    return null;
  }

  private sortBucket(bucket: CoffeeLogDayBucket): void {
    if (bucket.sorted) {
      return;
    }
    const source: CoffeeLog[] = this.source;
    bucket.indices.sort((left: number, right: number): number => {
      const compared: number = source[right].time.localeCompare(source[left].time);
      if (compared !== 0) {
        return compared;
      }
      // 同时间保持原数组先后稳定顺序。
      return left - right;
    });
    bucket.sorted = true;
  }

  private appendBucket(result: CoffeeLog[], bucket: CoffeeLogDayBucket): void {
    this.sortBucket(bucket);
    for (let index = 0; index < bucket.indices.length; index++) {
      result.push(cloneLog(this.source[bucket.indices[index]]));
    }
  }

  /** 某日记录副本：时间倒序（空时间在后），同时间保持原始顺序。 */
  forDate(date: string): CoffeeLog[] {
    const bucket: CoffeeLogDayBucket | undefined = this.days.get(date);
    if (bucket === undefined) {
      return [];
    }
    const result: CoffeeLog[] = [];
    this.appendBucket(result, bucket);
    return result;
  }

  private sortedDateKeys(): string[] {
    if (this.sortedDates !== null) {
      return this.sortedDates;
    }
    const dates: string[] = [];
    this.days.forEach((_bucket: CoffeeLogDayBucket, date: string) => {
      dates.push(date);
    });
    dates.sort((left: string, right: string): number =>
      left > right ? -1 : (left < right ? 1 : 0));
    this.sortedDates = dates;
    return dates;
  }

  /** 闭区间日期范围记录副本：降序二分定位起始日期，仅遍历命中日期桶。 */
  between(start: string, end: string): CoffeeLog[] {
    const result: CoffeeLog[] = [];
    if (start > end || this.days.size === 0) {
      return result;
    }
    const dates: string[] = this.sortedDateKeys();
    // 日期已按字符串降序排列：找到首个 <= end 的下标，之后持续命中直到 < start。
    let low: number = 0;
    let high: number = dates.length;
    while (low < high) {
      const mid: number = Math.floor((low + high) / 2);
      if (dates[mid] > end) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    for (let index = low; index < dates.length; index++) {
      const date: string = dates[index];
      if (date < start) {
        break;
      }
      const bucket: CoffeeLogDayBucket | undefined = this.days.get(date);
      if (bucket !== undefined) {
        this.appendBucket(result, bucket);
      }
    }
    return result;
  }

  hasLog(date: string): boolean {
    return this.days.get(date) !== undefined;
  }

  /** 当日汇总（新对象；sticker 为独立副本）。 */
  daySummary(date: string): CoffeeLogDaySummary {
    const bucket: CoffeeLogDayBucket | undefined = this.days.get(date);
    if (bucket === undefined) {
      return new CoffeeLogDaySummary(new IntakeTotals(0, 0, 0, 0), '', '', null);
    }
    const sticker: CoffeeLog | null = bucket.sticker === null
      ? null : cloneLog(bucket.sticker);
    return new CoffeeLogDaySummary(
      new IntakeTotals(bucket.caffeineMg, bucket.sugarG, bucket.caloriesKcal,
        bucket.indices.length),
      bucket.firstCup,
      bucket.lastCup,
      sticker
    );
  }

  totalForDate(date: string): IntakeTotals {
    const bucket: CoffeeLogDayBucket | undefined = this.days.get(date);
    if (bucket === undefined) {
      return new IntakeTotals(0, 0, 0, 0);
    }
    return new IntakeTotals(bucket.caffeineMg, bucket.sugarG, bucket.caloriesKcal,
      bucket.indices.length);
  }
}
