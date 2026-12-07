import { DeviceParams, ParamLimits, TemperatureUnit, defaultDeviceParams } from '../domain/device-params';
import { AppConfig } from '../domain/app-config';

export class ParamKeys {
  static readonly PRESET_TEMP_F: string = 'paramsPresetTempF';
  static readonly PRE_SOAK: string = 'paramsPreSoak';
  static readonly STANDSTILL: string = 'paramsStandstill';
  static readonly EXTRACTION: string = 'paramsExtraction';
  static readonly FLOW: string = 'paramsFlow';
  static readonly UNIT: string = 'paramsUnit';
}

/**
 * 工作参数状态（M3 先提供读取与温度写入，M5 补齐编辑/持久化）。
 * 温度按华氏存模型值，显示换算走 domain/device-params。
 */
export class DeviceParamsVM {
  static init(): void {
    const defaults: DeviceParams = defaultDeviceParams();
    DeviceParamsVM.ensure(ParamKeys.PRESET_TEMP_F, defaults.presetTemperatureF);
    DeviceParamsVM.ensure(ParamKeys.PRE_SOAK, defaults.preSoakSeconds);
    DeviceParamsVM.ensure(ParamKeys.STANDSTILL, defaults.standstillSeconds);
    DeviceParamsVM.ensure(ParamKeys.EXTRACTION, defaults.extractionSeconds);
    DeviceParamsVM.ensure(ParamKeys.FLOW, defaults.flow);
    DeviceParamsVM.ensure(ParamKeys.UNIT, defaults.unit);
  }

  private static ensure(key: string, value: number): void {
    if (AppStorage.get<number>(key) === undefined) {
      AppStorage.setOrCreate(key, value);
    }
  }

  static presetTemperatureF(): number {
    const value: number | undefined = AppStorage.get<number>(ParamKeys.PRESET_TEMP_F);
    return value === undefined ? ParamLimits.TEMP_DEFAULT_F : value;
  }

  static unit(): number {
    const value: number | undefined = AppStorage.get<number>(ParamKeys.UNIT);
    return value === undefined ? TemperatureUnit.CELSIUS : value;
  }

  static preSoak(): number {
    return DeviceParamsVM.number(ParamKeys.PRE_SOAK, AppConfig.PRE_SOAK_DEFAULT);
  }

  static standstill(): number {
    return DeviceParamsVM.number(ParamKeys.STANDSTILL, AppConfig.STANDSTILL_DEFAULT);
  }

  static extraction(): number {
    return DeviceParamsVM.number(ParamKeys.EXTRACTION, AppConfig.EXTRACTION_TIME_DEFAULT);
  }

  static flow(): number {
    const value: number = DeviceParamsVM.number(ParamKeys.FLOW, AppConfig.FLOW_DEFAULT);
    // 旧版本流速区间为 0–4：0 视为未设置，回到设备默认中位档。
    if (!Number.isFinite(value) || value < AppConfig.FLOW_MIN) {
      return AppConfig.FLOW_DEFAULT;
    }
    return Math.min(AppConfig.FLOW_MAX, Math.round(value));
  }

  static setUnit(unit: number): void {
    AppStorage.setOrCreate(ParamKeys.UNIT, unit);
  }

  /** 当前已保存参数快照（用于持久化）。 */
  static current(): DeviceParams {
    return new DeviceParams(
      DeviceParamsVM.presetTemperatureF(),
      DeviceParamsVM.preSoak(),
      DeviceParamsVM.standstill(),
      DeviceParamsVM.extraction(),
      DeviceParamsVM.flow(),
      DeviceParamsVM.unit()
    );
  }

  static setPresetTemperatureF(fahrenheit: number): void {
    AppStorage.setOrCreate(ParamKeys.PRESET_TEMP_F, fahrenheit);
  }

  /** 保存时一次性写回全部参数（含单位）。 */
  static apply(params: DeviceParams): void {
    AppStorage.setOrCreate(ParamKeys.PRESET_TEMP_F, params.presetTemperatureF);
    AppStorage.setOrCreate(ParamKeys.PRE_SOAK, params.preSoakSeconds);
    AppStorage.setOrCreate(ParamKeys.STANDSTILL, params.standstillSeconds);
    AppStorage.setOrCreate(ParamKeys.EXTRACTION, params.extractionSeconds);
    AppStorage.setOrCreate(ParamKeys.FLOW, params.flow);
    AppStorage.setOrCreate(ParamKeys.UNIT, params.unit);
  }

  /** 恢复默认设置。 */
  static applyDefaults(): void {
    DeviceParamsVM.apply(defaultDeviceParams());
  }

  private static number(key: string, fallback: number): number {
    const value: number | undefined = AppStorage.get<number>(key);
    return value === undefined ? fallback : value;
  }
}
