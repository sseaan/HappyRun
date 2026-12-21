import { Bean, BeanAmount, BeanRules } from './bean';
import { CoffeeLogRules, VolumeUnit } from './coffee-log';

export enum AmountStatus {
  VALID = 0,
  REQUIRED = 1,
  EXCEEDS = 2
}

export enum BeanDayKind {
  REST = 0,
  PEAK = 1
}

export enum CoffeeIntakeKind {
  CAFFEINE = 0,
  SUGAR = 1,
  CALORIES = 2
}

/** 表单数值的显示与解析；只清理浮点尾差，不对金额/输入强制舍入。 */
export class FormNumber {
  static normalize(value: number): number {
    if (!Number.isFinite(value)) {
      return 0;
    }
    const normalized: number = Number(value.toPrecision(12));
    return normalized === 0 ? 0 : normalized;
  }

  /** 用量等展示：保留原始精度并清掉浮点尾差。 */
  static amountText(value: number): string {
    return `${FormNumber.normalize(value)}`;
  }

  static optionalAmountText(value: number): string {
    return Number.isFinite(value) && value > 0 ? FormNumber.amountText(value) : '';
  }

  /** 金额展示：保持原始数值精度，不按分舍入或截断（如 19.995）。 */
  static moneyText(value: number): string {
    if (!Number.isFinite(value)) {
      return '0';
    }
    return `${value === 0 ? 0 : value}`;
  }

  static optionalMoneyText(value: number): string {
    return Number.isFinite(value) && value > 0 ? FormNumber.moneyText(value) : '';
  }

  /** 空串/非法文本按 0；保留符号与原始精度。 */
  static parseNumber(text: string): number {
    if (text.trim().length === 0) {
      return 0;
    }
    const value: number = Number(text);
    return Number.isFinite(value) ? value : 0;
  }

  /** 非负用量/花费输入：空串、非法、负数回到 0，不改写输入精度。 */
  static parseAmount(text: string): number {
    return Math.max(0, FormNumber.parseNumber(text));
  }

  /** 克数输入过滤：只保留数字与一个小数点，自动补全前导 0。 */
  static sanitizeDecimalInput(text: string): string {
    const normalized: string = text.replace(',', '.');
    let result: string = '';
    let hasDot: boolean = false;
    for (let index = 0; index < normalized.length; index++) {
      const ch: string = normalized.charAt(index);
      if (ch >= '0' && ch <= '9') {
        result += ch;
      } else if ((ch === '.' || ch === '。') && !hasDot) {
        hasDot = true;
        result += '.';
      }
    }
    if (result.startsWith('.')) {
      result = `0${result}`;
    }
    return result;
  }
}

/** 与 LibraryVM 共用 BeanAmount 刻度：≤0/过小视为未填写，超过可用余量视为超额。 */
export function validateAmount(amount: number, available: number): number {
  if (!BeanAmount.isPositive(amount)) {
    return AmountStatus.REQUIRED;
  }
  if (BeanAmount.compare(amount, available) > 0) {
    return AmountStatus.EXCEEDS;
  }
  return AmountStatus.VALID;
}

/** 扣减后的剩余量：与 LibraryVM 的扣减刻度一致，不低于 0。 */
export function remainingAfter(available: number, used: number): number {
  if (!Number.isFinite(available) || !Number.isFinite(used)) {
    return 0;
  }
  const result: number = BeanAmount.subtract(available, used);
  return BeanAmount.compare(result, 0) < 0 ? 0 : result;
}

/** 豆子编辑 / 详情共用的纯规则。 */
export class BeanFormRules {
  static consumedOf(bean: Bean): number {
    return FormNumber.normalize(Math.max(0, bean.grams - BeanRules.remainOf(bean)));
  }

  static remainFrom(grams: number, consumedText: string): number {
    let consumed: number = 0;
    if (consumedText.trim().length > 0) {
      consumed = Math.max(0, Math.min(grams, FormNumber.parseNumber(consumedText)));
    }
    return FormNumber.normalize(Math.max(0, grams - consumed));
  }

  /** 克价展示固定两位小数。 */
  static pricePerGramText(grams: number, price: number): string {
    return BeanRules.pricePerGramOf(grams, price).toFixed(2);
  }

  private static dayMin(kind: number): number {
    return kind === BeanDayKind.REST ? BeanRules.REST_DAYS_MIN : BeanRules.PEAK_DAYS_MIN;
  }

  private static dayMax(kind: number): number {
    return kind === BeanDayKind.REST ? BeanRules.REST_DAYS_MAX : BeanRules.PEAK_DAYS_MAX;
  }

  private static clampDay(kind: number, value: number): number {
    const fallback: number = kind === BeanDayKind.REST
      ? BeanRules.DEFAULT_REST_DAYS : BeanRules.DEFAULT_PEAK_DAYS;
    if (Number.isNaN(value)) {
      return fallback;
    }
    return Math.max(BeanFormRules.dayMin(kind),
      Math.min(BeanFormRules.dayMax(kind), value));
  }

  static clampRestDays(value: number): number {
    return BeanFormRules.clampDay(BeanDayKind.REST, value);
  }

  static clampPeakDays(value: number): number {
    return BeanFormRules.clampDay(BeanDayKind.PEAK, value);
  }

  static canStepDay(kind: number, current: number, delta: number): boolean {
    const next: number = current + delta;
    return next >= BeanFormRules.dayMin(kind) && next <= BeanFormRules.dayMax(kind);
  }

  static nextDay(kind: number, current: number, delta: number): number {
    return BeanFormRules.canStepDay(kind, current, delta) ? current + delta : current;
  }

  /** 海拔支持单值或 `1200~1900`，有单位时只展示一次 `m`。 */
  static altitudeText(value: string): string {
    const text: string = value.trim();
    if (text.length === 0) {
      return '—';
    }
    if (text.toLowerCase().endsWith('m')) {
      return text;
    }
    return `${text} m`;
  }

  static extractionText(value: number): string {
    return Number.isFinite(value) && value > 0 ? FormNumber.amountText(value) : '—';
  }
}

/** 咖啡记录编辑页的剂量与摄入规则。 */
export class CoffeeLogFormRules {
  /** 可用余量：编辑同豆记录时原记录豆量会在保存时退回，故先加回再截到整包。 */
  static availableRemain(bean: Bean, editing: boolean, originalBeanId: string,
    originalDoseGrams: number): number {
    let remain: number = BeanRules.remainOf(bean);
    if (editing && bean.id === originalBeanId && BeanAmount.isPositive(originalDoseGrams)) {
      remain = BeanAmount.add(remain, originalDoseGrams);
      if (BeanAmount.compare(remain, bean.grams) > 0) {
        remain = bean.grams;
      }
    }
    return Math.max(0, remain);
  }

  /** 编辑同豆沿用原记录豆量；否则优先该豆萃取参数豆重，再默认 18g，且不超过可用余量。 */
  static suggestedDose(bean: Bean, editing: boolean, originalBeanId: string,
    originalDoseGrams: number): number {
    const sameAsOriginal: boolean = editing && bean.id === originalBeanId &&
      BeanAmount.isPositive(originalDoseGrams);
    const suggested: number = sameAsOriginal
      ? originalDoseGrams
      : (BeanAmount.isPositive(bean.doseGrams) ?
        bean.doseGrams : CoffeeLogRules.DEFAULT_DOSE_GRAMS);
    const available: number = CoffeeLogFormRules.availableRemain(bean, editing,
      originalBeanId, originalDoseGrams);
    return Math.max(0, Math.min(suggested, available));
  }

  static intakeMin(kind: number): number {
    return kind === CoffeeIntakeKind.CAFFEINE ? CoffeeLogRules.CAFFEINE_MIN : 0;
  }

  static intakeMax(kind: number): number {
    if (kind === CoffeeIntakeKind.CAFFEINE) {
      return CoffeeLogRules.CAFFEINE_MAX;
    }
    return kind === CoffeeIntakeKind.SUGAR ? CoffeeLogRules.SUGAR_MAX : CoffeeLogRules.CALORIES_MAX;
  }

  static intakeStep(kind: number): number {
    if (kind === CoffeeIntakeKind.CAFFEINE) {
      return CoffeeLogRules.CAFFEINE_STEP;
    }
    return kind === CoffeeIntakeKind.SUGAR ? 5 : 25;
  }

  static intakePresets(kind: number): number[] {
    if (kind === CoffeeIntakeKind.CAFFEINE) {
      return CoffeeLogRules.CAFFEINE_PRESETS;
    }
    return kind === CoffeeIntakeKind.SUGAR ?
      CoffeeLogRules.SUGAR_PRESETS : CoffeeLogRules.CALORIE_PRESETS;
  }

  static clampIntake(kind: number, value: number): number {
    return Math.max(CoffeeLogFormRules.intakeMin(kind),
      Math.min(CoffeeLogFormRules.intakeMax(kind), Math.round(value)));
  }

  static canStepIntake(kind: number, current: number, delta: number): boolean {
    return delta < 0 ?
      current > CoffeeLogFormRules.intakeMin(kind) :
      current < CoffeeLogFormRules.intakeMax(kind);
  }
}

/**
 * 容量编辑状态：原始 ml 是唯一值。只切单位不改写原始 ml，
 * 用户手改数字后标记 dirty，保存/再切换时才按当前单位换回 ml。
 */
export class VolumeDraft {
  readonly volumeMl: number;
  readonly unit: number;
  readonly text: string;
  readonly dirty: boolean;

  constructor(volumeMl: number, unit: number, text: string, dirty: boolean) {
    this.volumeMl = volumeMl;
    this.unit = unit;
    this.text = text;
    this.dirty = dirty;
  }

  static stored(volumeMl: number, unit: number): VolumeDraft {
    const ml: number = Number.isFinite(volumeMl) ? Math.max(0, volumeMl) : 0;
    const display: number = CoffeeLogRules.toDisplayVolume(ml, unit);
    return new VolumeDraft(ml, unit, display > 0 ? `${display}` : '', false);
  }

  withText(text: string): VolumeDraft {
    const display: number = CoffeeLogRules.toDisplayVolume(this.volumeMl, this.unit);
    const typed: number = Number(text);
    const unchanged: boolean = text.length > 0 && !Number.isNaN(typed) && typed === display;
    return new VolumeDraft(this.volumeMl, this.unit, text, !unchanged);
  }

  effectiveMl(): number {
    if (!this.dirty) {
      return Number.isFinite(this.volumeMl) ? Math.max(0, this.volumeMl) : 0;
    }
    const value: number = Number(this.text);
    const display: number = Number.isFinite(value) ? Math.max(0, value) : 0;
    return CoffeeLogRules.toMl(display, this.unit);
  }

  withUnit(unit: number): VolumeDraft {
    if (unit === this.unit) {
      return this;
    }
    const ml: number = this.effectiveMl();
    const display: number = CoffeeLogRules.toDisplayVolume(ml, unit);
    return new VolumeDraft(ml, unit, `${display}`, false);
  }
}
