/**
 * 豆仓领域模型（咖啡豆库存与赏味进度）。
 *
 * 与 UI 无关：只描述豆子字段、克价换算与「养豆 → 赏味 → 衰退」的时间轴计算，
 * 文案映射由页面完成（domain 不依赖 Resource）。
 */

export enum BeanCategory {
  POUR_OVER = 0,
  ESPRESSO = 1
}

export enum BeanComposition {
  SOE = 0,
  BLEND = 1
}

export enum RoastLevel {
  ULTRA_LIGHT = 0,
  LIGHT = 1,
  MEDIUM = 2,
  MEDIUM_DARK = 3,
  DARK = 4
}

export enum ProcessType {
  WASHED = 0,
  NATURAL = 1,
  HONEY = 2,
  ANAEROBIC = 3,
  OTHER = 4
}

/** 一条存放状态变更记录。 */
export class StorageEvent {
  /** `YYYY-MM-DD HH:mm` */
  at: string;
  opened: boolean;
  refrigerated: boolean;

  constructor(at: string, opened: boolean, refrigerated: boolean) {
    this.at = at;
    this.opened = opened;
    this.refrigerated = refrigerated;
  }
}

/** 当前豆子所处的新鲜度阶段。 */
export enum BeanStage {
  RESTING = 0,
  PEAK = 1,
  DECLINED = 2
}

/**
 * 库存用量统一按 1e-6 克刻度计算，供 LibraryVM 扣减/退还与表单预览共用。
 * 保持原有四舍五入到刻度的数学规则，非法值行为与之前的 VM 私有实现一致。
 */
export class BeanAmount {
  static readonly SCALE: number = 1000000;

  private static scaled(value: number): number {
    return Math.round(value * BeanAmount.SCALE);
  }

  static isPositive(value: number): boolean {
    return Number.isFinite(value) && value > 0 && BeanAmount.scaled(value) > 0;
  }

  static compare(left: number, right: number): number {
    const scaledLeft: number = BeanAmount.scaled(left);
    const scaledRight: number = BeanAmount.scaled(right);
    if (scaledLeft < scaledRight) {
      return -1;
    }
    if (scaledLeft > scaledRight) {
      return 1;
    }
    return 0;
  }

  static subtract(left: number, right: number): number {
    const result: number = (BeanAmount.scaled(left) - BeanAmount.scaled(right)) /
      BeanAmount.SCALE;
    return result === 0 ? 0 : result;
  }

  static add(left: number, right: number): number {
    const result: number = (BeanAmount.scaled(left) + BeanAmount.scaled(right)) /
      BeanAmount.SCALE;
    return result === 0 ? 0 : result;
  }
}

/**
 * 一支豆子的完整记录。
 *
 * 时间字段用 `YYYY-MM-DD` 字符串保存：跨进程持久化时不受时区影响，
 * 换算成「第几天」时再按本地零点对齐。
 */
export class Bean {
  id: string;
  name: string;
  /** 整包克数。 */
  grams: number;
  /** 剩余克数（整包 − 累计已减少；咖啡记录按使用豆量扣减）。 */
  remainGrams: number;
  price: number;
  origin: string;
  roast: number;
  estate: string;
  processes: number[];
  variety: string;
  altitude: string;
  roastDate: string;
  flavors: string[];
  category: number;
  composition: number;
  /** 这支豆子的养豆天数（可单独设置，默认 14）。 */
  restDays: number;
  /** 这支豆子的赏味天数（可单独设置，默认 30）。 */
  peakDays: number;
  /** 豆子图片（应用沙箱 file:// URI；抠图后为透明 PNG）。 */
  imageUri: string;
  /** 烘焙商。 */
  roaster: string;
  /** 拼配成分（SOE 可留空）。 */
  blendComponents: string;
  /** 是否已开封。 */
  storageOpened: boolean;
  /** 是否冷藏。 */
  storageRefrigerated: boolean;
  /** 存放状态变更时间轴（旧 → 新）。 */
  storageEvents: StorageEvent[];
  /** 萃取参数：豆重（g），0 表示未记录。 */
  doseGrams: number;
  /** 萃取参数：液重（g），0 表示未记录。 */
  yieldGrams: number;
  /** 萃取参数：萃取时间（秒），0 表示未记录。 */
  extractionSeconds: number;
  /** 萃取参数：水温（摄氏度），0 表示未记录。 */
  waterTempC: number;
  /** 萃取参数：磨豆机刻度（界面显示为“磨粉粗细”），0 表示未记录。 */
  grinderSetting: number;
  /** 萃取参数：流速（按用户习惯记录，无强制单位），0 表示未记录。 */
  flowRate: number;

  constructor(
    id: string,
    name: string,
    grams: number,
    remainGrams: number,
    price: number,
    origin: string,
    roast: number,
    estate: string,
    processes: number[],
    variety: string,
    altitude: string,
    roastDate: string,
    flavors: string[],
    category: number,
    composition: number,
    restDays: number,
    peakDays: number,
    imageUri: string,
    roaster: string = '',
    blendComponents: string = '',
    storageOpened: boolean = false,
    storageRefrigerated: boolean = false,
    storageEvents: StorageEvent[] = [],
    doseGrams: number = 0,
    yieldGrams: number = 0,
    extractionSeconds: number = 0,
    waterTempC: number = 0,
    grinderSetting: number = 0,
    flowRate: number = 0
  ) {
    this.id = id;
    this.name = name;
    this.grams = grams;
    this.remainGrams = remainGrams;
    this.price = price;
    this.origin = origin;
    this.roast = roast;
    this.estate = estate;
    this.processes = processes;
    this.variety = variety;
    this.altitude = altitude;
    this.roastDate = roastDate;
    this.flavors = flavors;
    this.category = category;
    this.composition = composition;
    this.restDays = restDays;
    this.peakDays = peakDays;
    this.imageUri = imageUri;
    this.roaster = roaster;
    this.blendComponents = blendComponents;
    this.storageOpened = storageOpened;
    this.storageRefrigerated = storageRefrigerated;
    this.storageEvents = storageEvents;
    this.doseGrams = doseGrams;
    this.yieldGrams = yieldGrams;
    this.extractionSeconds = extractionSeconds;
    this.waterTempC = waterTempC;
    this.grinderSetting = grinderSetting;
    this.flowRate = flowRate;
  }
}

/** 新豆子的默认值。 */
export function defaultBeanRoastDate(): string {
  return BeanRules.todayKey();
}

export function defaultBeanRestDays(): number {
  return BeanRules.DEFAULT_REST_DAYS;
}

export function defaultBeanPeakDays(): number {
  return BeanRules.DEFAULT_PEAK_DAYS;
}

/**
 * 时间轴三段：养豆 / 赏味 / 衰退。
 * 衰退期没有用户输入，按固定 30 天作为视觉长度（不影响阶段判定，只影响条宽）。
 */
export class BeanTimeline {
  readonly restWeight: number;
  readonly peakWeight: number;
  readonly declineWeight: number;
  /** 当前进度在整条时间轴上的比例（0–100）。 */
  readonly progress: number;

  constructor(restWeight: number, peakWeight: number, declineWeight: number, progress: number) {
    this.restWeight = restWeight;
    this.peakWeight = peakWeight;
    this.declineWeight = declineWeight;
    this.progress = progress;
  }
}

export class BeanRules {
  static readonly DEFAULT_REST_DAYS: number = 14;
  static readonly DEFAULT_PEAK_DAYS: number = 30;
  static readonly DECLINE_DAYS: number = 30;
  /** 单支豆子可自定义的养豆 / 赏味天数范围。 */
  static readonly REST_DAYS_MIN: number = 0;
  static readonly REST_DAYS_MAX: number = 120;
  static readonly PEAK_DAYS_MIN: number = 1;
  static readonly PEAK_DAYS_MAX: number = 365;

  private static pad(value: number): string {
    return value < 10 ? `0${value}` : `${value}`;
  }

  static todayKey(): string {
    const now: Date = new Date();
    return `${now.getFullYear()}-${BeanRules.pad(now.getMonth() + 1)}-${BeanRules.pad(now.getDate())}`;
  }

  /** 存放状态时间轴用：`YYYY-MM-DD HH:mm`。 */
  static nowStamp(): string {
    const now: Date = new Date();
    return `${BeanRules.todayKey()} ${BeanRules.pad(now.getHours())}:${BeanRules.pad(now.getMinutes())}`;
  }

  /** 由年 / 月（1–12）/ 日拼出持久化用的日期键。 */
  static makeDateKey(year: number, month: number, day: number): string {
    return `${year}-${BeanRules.pad(month)}-${BeanRules.pad(day)}`;
  }

  /** 解析 `YYYY-MM-DD`；格式或自然日非法（如 2025-02-30）返回 null。 */
  static parseDate(text: string): Date | null {
    if (!/^[0-9]{4}-[0-9]{2}-[0-9]{2}$/.test(text)) {
      return null;
    }
    const parts: string[] = text.split('-');
    const year: number = Number(parts[0]);
    const month: number = Number(parts[1]);
    const day: number = Number(parts[2]);
    const date: Date = new Date(year, month - 1, day);
    if (date.getFullYear() !== year || date.getMonth() !== month - 1 || date.getDate() !== day) {
      return null;
    }
    return date;
  }

  /** 相差的自然日（取本地年月日后按 UTC 日序计算，不受夏令时影响）。 */
  static dayDiff(from: Date, to: Date): number {
    const start: number = Date.UTC(from.getFullYear(), from.getMonth(), from.getDate());
    const end: number = Date.UTC(to.getFullYear(), to.getMonth(), to.getDate());
    return Math.floor((end - start) / 86400000);
  }

  /** 烘焙后经过的天数；烘焙日期在未来时按 0 处理。 */
  static ageDays(roastDate: string, now: Date): number {
    const date: Date | null = BeanRules.parseDate(roastDate);
    if (date === null) {
      return 0;
    }
    return Math.max(0, BeanRules.dayDiff(date, now));
  }


  /** 存放状态对熟成速度的影响：冷冻≈暂停(×0.1)，已开封常温×1.2，未开封×1.0。 */
  static maturationFactorOf(opened: boolean, refrigerated: boolean): number {
    if (refrigerated) {
      return 0.1;
    }
    return opened ? 1.2 : 1.0;
  }

  static maturationFactor(bean: Bean): number {
    return BeanRules.maturationFactorOf(bean.storageOpened, bean.storageRefrigerated);
  }

  /** 倍率文案（`0.1` / `1.0` / `1.2`），页面统一用它拼「×0.1」胶囊。 */
  static maturationFactorText(opened: boolean, refrigerated: boolean): string {
    const factor: number = BeanRules.maturationFactorOf(opened, refrigerated);
    if (factor === 0.1) {
      return '0.1';
    }
    return factor === 1.2 ? '1.2' : '1.0';
  }

  /** 等效熟成天数（烘焙后实际天数 × 存放状态系数）。 */
  static effectiveAgeDays(bean: Bean, now: Date): number {
    return BeanRules.ageDays(bean.roastDate, now) * BeanRules.maturationFactor(bean);
  }

  static effectiveAgeDaysOfFields(roastDate: string, opened: boolean, refrigerated: boolean,
    now: Date): number {
    return BeanRules.ageDays(roastDate, now) * BeanRules.maturationFactorOf(opened, refrigerated);
  }

  static effectiveStageOf(bean: Bean, now: Date): number {
    return BeanRules.effectiveStageOfFields(bean.roastDate, bean.restDays, bean.peakDays,
      bean.storageOpened, bean.storageRefrigerated, now);
  }

  static effectiveStageOfFields(roastDate: string, restDays: number, peakDays: number,
    opened: boolean, refrigerated: boolean, now: Date): number {
    const age: number = BeanRules.ageDays(roastDate, now) * BeanRules.maturationFactorOf(opened, refrigerated);
    if (age < restDays) {
      return BeanStage.RESTING;
    }
    if (age < restDays + peakDays) {
      return BeanStage.PEAK;
    }
    return BeanStage.DECLINED;
  }

  /** 是否记录了至少一项萃取参数。 */
  static hasExtractionParameters(bean: Bean): boolean {
    return bean.doseGrams > 0 || bean.yieldGrams > 0 || bean.extractionSeconds > 0 ||
      bean.waterTempC > 0 || bean.grinderSetting > 0 || bean.flowRate > 0;
  }

  static effectiveDaysToRestEnd(bean: Bean, now: Date): number {
    return bean.restDays - BeanRules.effectiveAgeDays(bean, now);
  }

  static effectiveDaysToPeakEnd(bean: Bean, now: Date): number {
    return bean.restDays + bean.peakDays - BeanRules.effectiveAgeDays(bean, now);
  }


  static effectiveProgressOfFields(roastDate: string, restDays: number, peakDays: number,
    opened: boolean, refrigerated: boolean, now: Date): number {
    const total: number = Math.max(1, restDays + Math.max(1, peakDays) + BeanRules.DECLINE_DAYS);
    const age: number = BeanRules.effectiveAgeDaysOfFields(roastDate, opened, refrigerated, now);
    return Math.min(100, Math.max(0, age * 100 / total));
  }

  /** 克价（元/克）；克数无效时返回 0。 */
  static pricePerGram(bean: Bean): number {
    if (bean.grams <= 0) {
      return 0;
    }
    return bean.price / bean.grams;
  }

  /** 剩余克数（0 ≤ remain ≤ 总量）。 */
  static remainOf(bean: Bean): number {
    return Math.max(0, Math.min(bean.grams, bean.remainGrams));
  }


  static pricePerGramOf(grams: number, price: number): number {
    if (grams <= 0 || price < 0) {
      return 0;
    }
    return price / grams;
  }


  static timelineOfFields(roastDate: string, restDays: number, peakDays: number, now: Date): BeanTimeline {
    const restWeight: number = Math.max(0, Math.round(restDays));
    const peakWeight: number = Math.max(1, Math.round(peakDays));
    const declineWeight: number = BeanRules.DECLINE_DAYS;
    const total: number = restWeight + peakWeight + declineWeight;
    const age: number = BeanRules.ageDays(roastDate, now);
    const progress: number = Math.min(100, Math.max(0, age * 100 / total));
    return new BeanTimeline(restWeight, peakWeight, declineWeight, progress);
  }

  /** 年 / 月 / 日，供日期文案资源使用。 */
  static dateParts(text: string): number[] {
    const date: Date | null = BeanRules.parseDate(text);
    if (date === null) {
      return [0, 0, 0];
    }
    return [date.getFullYear(), date.getMonth() + 1, date.getDate()];
  }
}
