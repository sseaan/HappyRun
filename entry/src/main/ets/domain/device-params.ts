import { AppConfig } from './app-config';

/**
 * 温度单位（本项目内部枚举，默认摄氏）。
 *
 * 注意：APK 的 `TemperatureUnit` 实例只有 `0/1` 两个值，但名称在对象池中不可辨
 * （B 级证据），因此这里**不复刻**其数值，只保证本项目内自洽；
 * 单位不会下发给设备，只用于显示换算与本地持久化。
 */
export enum TemperatureUnit {
  CELSIUS = 0,
  FAHRENHEIT = 1
}

/** 模型内部按华氏存储（规格 2.4），只在显示/提交边界换算。 */
export function celsiusToFahrenheit(celsius: number): number {
  return Math.round(celsius * 1.8 + 32);
}

export function fahrenheitToCelsius(fahrenheit: number): number {
  return Math.round((fahrenheit - 32) / 1.8);
}

/** 模型值（℉）→ 显示值（当前单位）。 */
export function displayTemperature(fahrenheit: number, unit: number): number {
  return unit === TemperatureUnit.CELSIUS
    ? fahrenheitToCelsius(fahrenheit)
    : Math.round(fahrenheit);
}

/** 显示值（当前单位）→ 模型值（℉）。 */
export function modelTemperature(display: number, unit: number): number {
  return unit === TemperatureUnit.CELSIUS
    ? celsiusToFahrenheit(display)
    : Math.round(display);
}

/** 设备预设温度范围与默认值。 */
export class ParamLimits {
  static readonly TEMP_MIN_F: number = AppConfig.TEMP_MIN_F;
  static readonly TEMP_MAX_F: number = AppConfig.TEMP_MAX_F;
  static readonly TEMP_DEFAULT_F: number = celsiusToFahrenheit(AppConfig.TEMP_DEFAULT_C);
}

/** 显示单位下的最小/最大温度。 */
export function displayTempMin(unit: number): number {
  return displayTemperature(ParamLimits.TEMP_MIN_F, unit);
}

export function displayTempMax(unit: number): number {
  return displayTemperature(ParamLimits.TEMP_MAX_F, unit);
}

/** 夹紧到允许范围（输入输出均为显示单位）。 */
export function clampDisplayTemperature(display: number, unit: number): number {
  const min: number = displayTempMin(unit);
  const max: number = displayTempMax(unit);
  return Math.max(min, Math.min(max, Math.round(display)));
}

/** 按显示单位增减温度（delta 为显示单位，例如 ±1）。 */
export function shiftTemperature(fahrenheit: number, delta: number, unit: number): number {
  const next: number = clampDisplayTemperature(
    displayTemperature(fahrenheit, unit) + delta, unit);
  return modelTemperature(next, unit);
}

/**
 * 流速档位（设备原生 1–15 档，默认 8）。
 * 低 / 中 / 高 按滑杆长度**三等分**：1–5→低、6–10→中、11–15→高。
 */
export const FLOW_LEVEL_LOW: number = 0;
export const FLOW_LEVEL_MEDIUM: number = 1;
export const FLOW_LEVEL_HIGH: number = 2;

export function flowLevel(flow: number): number {
  const min: number = AppConfig.FLOW_MIN;
  const max: number = AppConfig.FLOW_MAX;
  if (max <= min) {
    return FLOW_LEVEL_MEDIUM;
  }
  const band: number = (max - min) / 3;
  if (flow < min + band) {
    return FLOW_LEVEL_LOW;
  }
  if (flow < min + band * 2) {
    return FLOW_LEVEL_MEDIUM;
  }
  return FLOW_LEVEL_HIGH;
}

/** 工作参数（规格 4.4）：温度、预浸泡、停顿、萃取时间、流速、单位。 */
export class DeviceParams {
  readonly presetTemperatureF: number;
  readonly preSoakSeconds: number;
  readonly standstillSeconds: number;
  readonly extractionSeconds: number;
  readonly flow: number;
  readonly unit: number;

  constructor(
    presetTemperatureF: number,
    preSoakSeconds: number,
    standstillSeconds: number,
    extractionSeconds: number,
    flow: number,
    unit: number
  ) {
    this.presetTemperatureF = presetTemperatureF;
    this.preSoakSeconds = preSoakSeconds;
    this.standstillSeconds = standstillSeconds;
    this.extractionSeconds = extractionSeconds;
    this.flow = flow;
    this.unit = unit;
  }
}

export function isValidPresetTemperature(fahrenheit: number): boolean {
  return Number.isInteger(fahrenheit) && fahrenheit >= AppConfig.TEMP_MIN_F && fahrenheit <= AppConfig.TEMP_MAX_F;
}

export function isValidWorkParams(preSoak: number, standstill: number, extraction: number, flow: number): boolean {
  return Number.isInteger(preSoak) && preSoak >= AppConfig.PRE_SOAK_MIN && preSoak <= AppConfig.PRE_SOAK_MAX &&
    Number.isInteger(standstill) && standstill >= AppConfig.STANDSTILL_MIN && standstill <= AppConfig.STANDSTILL_MAX &&
    Number.isInteger(extraction) && extraction >= AppConfig.EXTRACTION_TIME_MIN &&
    extraction <= AppConfig.EXTRACTION_TIME_MAX &&
    (extraction - AppConfig.EXTRACTION_TIME_MIN) % AppConfig.EXTRACTION_TIME_STEP === 0 &&
    Number.isInteger(flow) && flow >= AppConfig.FLOW_MIN && flow <= AppConfig.FLOW_MAX;
}

function normalizeValue(value: number, min: number, max: number, fallback: number, step: number = 1): number {
  if (!Number.isFinite(value)) {
    return fallback;
  }
  const bounded: number = Math.max(min, Math.min(max, value));
  return min + Math.round((bounded - min) / step) * step;
}

/** 只用于载入旧数据。新草稿与设备回读必须按原值校验。 */
export function normalizeDeviceParams(params: DeviceParams): DeviceParams {
  return new DeviceParams(
    normalizeValue(params.presetTemperatureF, AppConfig.TEMP_MIN_F, AppConfig.TEMP_MAX_F, ParamLimits.TEMP_DEFAULT_F),
    normalizeValue(params.preSoakSeconds, AppConfig.PRE_SOAK_MIN, AppConfig.PRE_SOAK_MAX, AppConfig.PRE_SOAK_DEFAULT),
    normalizeValue(params.standstillSeconds, AppConfig.STANDSTILL_MIN, AppConfig.STANDSTILL_MAX,
      AppConfig.STANDSTILL_DEFAULT),
    normalizeValue(params.extractionSeconds, AppConfig.EXTRACTION_TIME_MIN, AppConfig.EXTRACTION_TIME_MAX,
      AppConfig.EXTRACTION_TIME_DEFAULT, AppConfig.EXTRACTION_TIME_STEP),
    params.flow < AppConfig.FLOW_MIN ? AppConfig.FLOW_DEFAULT :
      normalizeValue(params.flow, AppConfig.FLOW_MIN, AppConfig.FLOW_MAX, AppConfig.FLOW_DEFAULT),
    params.unit === TemperatureUnit.FAHRENHEIT ? TemperatureUnit.FAHRENHEIT : TemperatureUnit.CELSIUS
  );
}

/** 默认参数（设备未回读前的兜底值）。 */
export function defaultDeviceParams(): DeviceParams {
  return new DeviceParams(
    ParamLimits.TEMP_DEFAULT_F,
    AppConfig.PRE_SOAK_DEFAULT,
    AppConfig.STANDSTILL_DEFAULT,
    AppConfig.EXTRACTION_TIME_DEFAULT,
    AppConfig.FLOW_DEFAULT,
    AppConfig.DEFAULT_UNIT_IS_CELSIUS ? TemperatureUnit.CELSIUS : TemperatureUnit.FAHRENHEIT
  );
}
