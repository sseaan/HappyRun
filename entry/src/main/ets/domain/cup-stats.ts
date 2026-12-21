/**
 * 杯数统计编码解析与索引。
 *
 * 编码保持历史格式 `YYYY-MM-DD=n;...`。一次解析同时建立每日与每月索引，
 * 周/月/年查询只读取索引，不再重复拆分原始字符串。
 */

function pad2(value: number): string {
  return value < 10 ? `0${value}` : `${value}`;
}

function isYearMonthPrefix(key: string): boolean {
  return /^[0-9]{4}-(0[1-9]|1[0-2])/.test(key);
}

/** 一次解析后的杯数索引：total 兼容原总杯数语义，daily 按日期、monthly 按 YYYY-MM。 */
export class CupStatsIndex {
  readonly total: number;
  private readonly daily: Map<string, number>;
  private readonly monthly: Map<string, number>;

  constructor(total: number, daily: Map<string, number>, monthly: Map<string, number>) {
    this.total = total;
    this.daily = daily;
    this.monthly = monthly;
  }

  /** 指定日期键（YYYY-MM-DD）的杯数；同一键重复出现时沿用原 countOf 的首项语义。 */
  countOn(dayKey: string): number {
    const value: number | undefined = this.daily.get(dayKey);
    return value === undefined ? 0 : value;
  }

  /** 指定年月的合计；沿用原年度查询对所有同前缀项的求和语义。 */
  countInMonth(year: number, month: number): number {
    const key: string = `${year}-${pad2(month)}`;
    const value: number | undefined = this.monthly.get(key);
    return value === undefined ? 0 : value;
  }
}

export class CupStatsCodec {
  /** 解析完整编码串；空串返回空索引。 */
  static parse(encoded: string): CupStatsIndex {
    const daily: Map<string, number> = new Map<string, number>();
    const monthly: Map<string, number> = new Map<string, number>();
    let total: number = 0;
    if (encoded.length > 0) {
      const segments: string[] = encoded.split(';');
      for (let index = 0; index < segments.length; index++) {
        const segment: string = segments[index];
        const separator: number = segment.indexOf('=');
        if (separator < 0 || segment.indexOf('=', separator + 1) >= 0) {
          continue;
        }
        const key: string = segment.substring(0, separator);
        const value: number = Number(segment.substring(separator + 1));
        total += value;
        if (!daily.has(key)) {
          daily.set(key, value);
        }
        if (isYearMonthPrefix(key)) {
          const prefix: string = key.substring(0, 7);
          const previous: number | undefined = monthly.get(prefix);
          monthly.set(prefix, previous === undefined ? value : previous + value);
        }
      }
    }
    return new CupStatsIndex(total, daily, monthly);
  }

  /** 保持历史编码顺序与去空段规则，更新/追加某一天计数。 */
  static put(encoded: string, key: string, count: number): string {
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
}
