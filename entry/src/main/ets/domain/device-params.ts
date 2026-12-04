import { MockConfig } from './mock-config';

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

/** 温度范围与默认值：直接沿用 APK 的华氏区间（100–208℉ ≈ 38–98℃）。 */
export class ParamLimits {
  static readonly TEMP_MIN_F: number = MockConfig.TEMP_MIN_F;
  static readonly TEMP_MAX_F: number = MockConfig.TEMP_MAX_F;
  static readonly TEMP_DEFAULT_F: number = celsiusToFahrenheit(MockConfig.TEMP_DEFAULT_C);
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
 * 流速档位（逆向结果：设置页把 0–4 的流速映射为“低 / 中 / 高”）。
 * 低 / 中 / 高 始终按滑杆长度**三等分**：0–1→低、2→中、3–4→高（0–4 区间）。
 */
export const FLOW_LEVEL_LOW: number = 0;
export const FLOW_LEVEL_MEDIUM: number = 1;
export const FLOW_LEVEL_HIGH: number = 2;

export function flowLevel(flow: number): number {
  const min: number = MockConfig.FLOW_MIN;
  const max: number = MockConfig.FLOW_MAX;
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

/** 默认参数（演示值，全部来自 mock-config）。 */
export function defaultDeviceParams(): DeviceParams {
  return new DeviceParams(
    ParamLimits.TEMP_DEFAULT_F,
    MockConfig.PRE_SOAK_DEFAULT,
    MockConfig.STANDSTILL_DEFAULT,
    MockConfig.EXTRACTION_TIME_DEFAULT,
    MockConfig.FLOW_DEFAULT,
    MockConfig.DEFAULT_UNIT_IS_CELSIUS ? TemperatureUnit.CELSIUS : TemperatureUnit.FAHRENHEIT
  );
}
