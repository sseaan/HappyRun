/**
 * 咖啡摄入记录（记录页的独立记录源）。
 *
 * 一条记录对应「某天喝的一杯咖啡」：可关联豆子并按粉量扣减豆仓剩余，
 * 咖啡因 / 糖 / 热量由用户手动填写（不做估算，避免把演示数值当成真实营养数据）。
 */
export enum CoffeeCategory {
  AMERICANO = 0,
  LATTE = 1,
  /** 旧记录兼容：新表单不再提供。 */
  COCONUT_LATTE = 2,
  FLAT_WHITE = 3,
  POUR_OVER = 4,
  DIRTY = 5,
  COLD_BREW = 6,
  SUPER_EXTRACTION = 7
}

export enum VolumeUnit {
  ML = 0,
  OZ = 1
}

export enum DrinkTemperature {
  ICED = 0,
  HOT = 1
}

export class CoffeeLog {
  id: string;
  /** `YYYY-MM-DD` */
  date: string;
  /** 关联的豆子 id（空串表示不关联豆仓，不扣减剩余）。 */
  beanId: string;
  /** 豆子名称快照（豆子被删除后记录仍可读）。 */
  beanName: string;
  /** 本次使用的豆量（克）；关联豆子时按此扣减剩余。 */
  doseGrams: number;
  caffeineMg: number;
  sugarG: number;
  caloriesKcal: number;
  /** `HH:mm` */
  time: string;
  /** 店名 + 品名 */
  drinkName: string;
  category: number;
  /** 容量统一存 ml，展示时按 unit 换算。 */
  volumeMl: number;
  volumeUnit: number;
  temperature: number;
  cost: number;
  /** 1–5 星，0 表示未评。 */
  rating: number;
  note: string;
  /** 是否加入快捷模板（当前只持久化，不做模板管理）。 */
  template: boolean;
  /** 咖啡照片贴纸（应用沙箱透明 PNG；空串表示未添加）。 */
  imageUri: string;
  /** 贴纸主体大小倍率（0.6–1.4，1 为默认）。 */
  imageScale: number;

  constructor(
    id: string,
    date: string,
    beanId: string,
    beanName: string,
    doseGrams: number,
    caffeineMg: number,
    sugarG: number,
    caloriesKcal: number,
    time: string,
    drinkName: string,
    category: number,
    volumeMl: number,
    volumeUnit: number,
    temperature: number,
    cost: number,
    rating: number,
    note: string,
    template: boolean,
    imageUri: string,
    imageScale: number
  ) {
    this.id = id;
    this.date = date;
    this.beanId = beanId;
    this.beanName = beanName;
    this.doseGrams = doseGrams;
    this.caffeineMg = caffeineMg;
    this.sugarG = sugarG;
    this.caloriesKcal = caloriesKcal;
    this.time = time;
    this.drinkName = drinkName;
    this.category = category;
    this.volumeMl = volumeMl;
    this.volumeUnit = volumeUnit;
    this.temperature = temperature;
    this.cost = cost;
    this.rating = rating;
    this.note = note;
    this.template = template;
    this.imageUri = imageUri;
    this.imageScale = imageScale;
  }
}

export class CoffeeLogRules {
  /** 关联豆子时预填的默认使用豆量（克），保存前可修改。 */
  static readonly DEFAULT_DOSE_GRAMS: number = 18;
  static readonly ML_PER_OZ: number = 29.5735;
  static readonly SUGAR_MAX: number = 50;
  static readonly CALORIES_MAX: number = 500;
  static readonly CAFFEINE_MIN: number = 0;
  static readonly CAFFEINE_MAX: number = 400;
  static readonly CAFFEINE_STEP: number = 15;
  static readonly CAFFEINE_PRESETS: number[] = [40, 63, 75, 95, 120, 150, 200];
  static readonly SUGAR_PRESETS: number[] = [0, 5, 10, 15, 20, 35, 50];
  static readonly CALORIE_PRESETS: number[] = [0, 50, 100, 150, 200, 250, 300];
  /** 贴纸主体大小倍率范围（编辑页滑杆）。 */
  static readonly STICKER_SCALE_MIN: number = 0.6;
  static readonly STICKER_SCALE_MAX: number = 1.4;

  /** 把任意输入夹到贴纸倍率范围内；缺省/非法值按 1 处理。 */
  static clampStickerScale(value: number): number {
    if (Number.isNaN(value) || value <= 0) {
      return 1;
    }
    return Math.min(CoffeeLogRules.STICKER_SCALE_MAX,
      Math.max(CoffeeLogRules.STICKER_SCALE_MIN, value));
  }

  static caffeineReference(category: number): number {
    if (category === CoffeeCategory.AMERICANO) {
      return 120;
    }
    if (category === CoffeeCategory.FLAT_WHITE) {
      return 95;
    }
    if (category === CoffeeCategory.POUR_OVER) {
      return 90;
    }
    if (category === CoffeeCategory.DIRTY) {
      return 80;
    }
    if (category === CoffeeCategory.COLD_BREW) {
      return 150;
    }
    if (category === CoffeeCategory.SUPER_EXTRACTION) {
      return 160;
    }
    if (category === CoffeeCategory.COCONUT_LATTE) {
      return 75;
    }
    return 75;
  }

  static caloriesReference(category: number): number {
    if (category === CoffeeCategory.AMERICANO) {
      return 5;
    }
    if (category === CoffeeCategory.COCONUT_LATTE) {
      return 220;
    }
    if (category === CoffeeCategory.FLAT_WHITE) {
      return 150;
    }
    if (category === CoffeeCategory.POUR_OVER) {
      return 5;
    }
    if (category === CoffeeCategory.DIRTY) {
      return 120;
    }
    if (category === CoffeeCategory.COLD_BREW) {
      return 10;
    }
    if (category === CoffeeCategory.SUPER_EXTRACTION) {
      return 15;
    }
    return 190;
  }

  static toDisplayVolume(volumeMl: number, unit: number): number {
    if (unit === VolumeUnit.OZ) {
      return Math.round(volumeMl / CoffeeLogRules.ML_PER_OZ * 10) / 10;
    }
    return Math.round(volumeMl);
  }

  static toMl(displayVolume: number, unit: number): number {
    if (unit === VolumeUnit.OZ) {
      return Math.round(displayVolume * CoffeeLogRules.ML_PER_OZ);
    }
    return Math.round(displayVolume);
  }
}

/** 每日摄入上限（参考图：咖啡因 400mg / 糖 50g / 热量 500 大卡）。 */
export class CoffeeLimits {
  static readonly CAFFEINE_MG: number = 400;
  static readonly SUGAR_G: number = 50;
  static readonly CALORIES_KCAL: number = 500;
}

/** 一个日期或一段日期的摄入合计。 */
export class IntakeTotals {
  readonly caffeineMg: number;
  readonly sugarG: number;
  readonly caloriesKcal: number;
  readonly count: number;

  constructor(caffeineMg: number, sugarG: number, caloriesKcal: number, count: number) {
    this.caffeineMg = caffeineMg;
    this.sugarG = sugarG;
    this.caloriesKcal = caloriesKcal;
    this.count = count;
  }
}
