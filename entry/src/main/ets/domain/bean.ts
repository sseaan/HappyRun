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
  /** 剩余克数（新建咖啡记录时按粉量扣减）。 */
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
  restDays: number;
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
    storageEvents: StorageEvent[] = []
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

  /** 解析 `YYYY-MM-DD`；非法值返回 null。 */
  static parseDate(text: string): Date | null {
    if (text.length !== 10) {
      return null;
    }
    const parts: string[] = text.split('-');
    if (parts.length !== 3) {
      return null;
    }
    const year: number = Number(parts[0]);
    const month: number = Number(parts[1]);
    const day: number = Number(parts[2]);
    if (Number.isNaN(year) || Number.isNaN(month) || Number.isNaN(day)) {
      return null;
    }
    if (month < 1 || month > 12 || day < 1 || day > 31) {
      return null;
    }
    return new Date(year, month - 1, day);
  }

  /** 相差的自然日（按本地零点对齐，to 晚于 from 时为正）。 */
  static dayDiff(from: Date, to: Date): number {
    const start: number = new Date(from.getFullYear(), from.getMonth(), from.getDate()).getTime();
    const end: number = new Date(to.getFullYear(), to.getMonth(), to.getDate()).getTime();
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

  static stageOf(bean: Bean, now: Date): number {
    return BeanRules.stageOfFields(bean.roastDate, bean.restDays, bean.peakDays, now);
  }

  /** 只依赖三个字段的版本，供表单预览与时间条组件复用。 */
  static stageOfFields(roastDate: string, restDays: number, peakDays: number, now: Date): number {
    const age: number = BeanRules.ageDays(roastDate, now);
    if (age < restDays) {
      return BeanStage.RESTING;
    }
    if (age < restDays + peakDays) {
      return BeanStage.PEAK;
    }
    return BeanStage.DECLINED;
  }

  /** 存放状态对熟成速度的影响：冷冻≈暂停，已开封常温×1.5。 */
  static maturationFactor(bean: Bean): number {
    if (bean.storageRefrigerated) {
      return 0.1;
    }
    return bean.storageOpened ? 1.5 : 1.0;
  }

  /** 等效熟成天数（烘焙后实际天数 × 存放状态系数）。 */
  static effectiveAgeDays(bean: Bean, now: Date): number {
    return BeanRules.ageDays(bean.roastDate, now) * BeanRules.maturationFactor(bean);
  }

  static effectiveAgeDaysOfFields(roastDate: string, opened: boolean, refrigerated: boolean,
    now: Date): number {
    const factor: number = refrigerated ? 0.1 : (opened ? 1.5 : 1.0);
    return BeanRules.ageDays(roastDate, now) * factor;
  }

  static effectiveStageOf(bean: Bean, now: Date): number {
    return BeanRules.effectiveStageOfFields(bean.roastDate, bean.restDays, bean.peakDays,
      bean.storageOpened, bean.storageRefrigerated, now);
  }

  static effectiveStageOfFields(roastDate: string, restDays: number, peakDays: number,
    opened: boolean, refrigerated: boolean, now: Date): number {
    const factor: number = refrigerated ? 0.1 : (opened ? 1.5 : 1.0);
    const age: number = BeanRules.ageDays(roastDate, now) * factor;
    if (age < restDays) {
      return BeanStage.RESTING;
    }
    if (age < restDays + peakDays) {
      return BeanStage.PEAK;
    }
    return BeanStage.DECLINED;
  }

  static effectiveDaysToRestEnd(bean: Bean, now: Date): number {
    return bean.restDays - BeanRules.effectiveAgeDays(bean, now);
  }

  static effectiveDaysToPeakEnd(bean: Bean, now: Date): number {
    return bean.restDays + bean.peakDays - BeanRules.effectiveAgeDays(bean, now);
  }

  /** 等效进度（0–100），用于熟成进度条/圆环。 */
  static effectiveProgress(bean: Bean, now: Date): number {
    return BeanRules.effectiveProgressOfFields(bean.roastDate, bean.restDays, bean.peakDays,
      bean.storageOpened, bean.storageRefrigerated, now);
  }

  static effectiveProgressOfFields(roastDate: string, restDays: number, peakDays: number,
    opened: boolean, refrigerated: boolean, now: Date): number {
    const total: number = Math.max(1, restDays + Math.max(1, peakDays) + BeanRules.DECLINE_DAYS);
    const age: number = BeanRules.effectiveAgeDaysOfFields(roastDate, opened, refrigerated, now);
    return Math.min(100, Math.max(0, age * 100 / total));
  }

  /** 距离养豆结束 / 赏味期结束还有几天（衰退期为负值）。 */
  static daysToPeakEnd(bean: Bean, now: Date): number {
    return BeanRules.daysToPeakEndOf(bean.roastDate, bean.restDays, bean.peakDays, now);
  }

  static daysToPeakEndOf(roastDate: string, restDays: number, peakDays: number, now: Date): number {
    return restDays + peakDays - BeanRules.ageDays(roastDate, now);
  }

  static daysToRestEnd(bean: Bean, now: Date): number {
    return BeanRules.daysToRestEndOf(bean.roastDate, bean.restDays, now);
  }

  static daysToRestEndOf(roastDate: string, restDays: number, now: Date): number {
    return restDays - BeanRules.ageDays(roastDate, now);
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

  /** 剩余比例 0–1；总量为 0 时返回 0。 */
  static remainRatio(bean: Bean): number {
    if (bean.grams <= 0) {
      return 0;
    }
    return BeanRules.remainOf(bean) / bean.grams;
  }

  static pricePerGramOf(grams: number, price: number): number {
    if (grams <= 0 || price < 0) {
      return 0;
    }
    return price / grams;
  }

  /** 三段权重与进度；所有输入都做过保护，页面可直接用于布局。 */
  static timelineOf(bean: Bean, now: Date): BeanTimeline {
    return BeanRules.timelineOfFields(bean.roastDate, bean.restDays, bean.peakDays, now);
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
