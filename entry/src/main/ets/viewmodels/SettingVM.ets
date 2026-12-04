import { DeviceParams, defaultDeviceParams } from '../domain/device-params';
import { MockConfig } from '../domain/mock-config';
import { isWorkingState } from '../domain/device-state';
import { DemoInjection, DemoScenario } from '../services/demo-injection';
import { ControlVM } from './ControlVM';
import { DeviceKeys } from './DeviceKeys';
import { DeviceParamsVM, ParamKeys } from './DeviceParamsVM';
import { StorageService } from '../services/storage';
import { DeviceListVM } from './DeviceListVM';
import { DeviceService } from '../services/device-service';

/** 设置页草稿状态键（保存成功后才写回 DeviceParamsVM）。 */
export class SettingKeys {
  static readonly TEMP_F: string = 'settingDraftTempF';
  static readonly PRE_SOAK: string = 'settingDraftPreSoak';
  static readonly STANDSTILL: string = 'settingDraftStandstill';
  static readonly EXTRACTION: string = 'settingDraftExtraction';
  static readonly FLOW: string = 'settingDraftFlow';
  static readonly SAVING: string = 'settingSaving';
}

/** 保存结果（规格 4.4 保存流程）。 */
export enum SaveResult {
  OK = 0,
  NOT_CONNECTED = 1,
  WORKING = 2,
  FAILED = 3
}

/** 恢复默认结果。 */
export enum ResetResult {
  OK = 0,
  NOT_CONNECTED = 1,
  WORKING = 2,
  FAILED = 3
}

/**
 * 设置页 ViewModel（M5）。
 *
 * - 草稿与已保存参数分离：失败保留草稿，成功才写回；
 * - 单位属于草稿的一部分，保存后统一生效（展示边界换算）；
 * - 保存/恢复的延迟来自 mock-config，页面只负责遮罩与文案。
 */
export class SettingVM {
  /** 进入页面：用已保存参数填充草稿（“重进页面值不丢”）。 */
  static begin(): void {
    AppStorage.setOrCreate(SettingKeys.TEMP_F, DeviceParamsVM.presetTemperatureF());
    AppStorage.setOrCreate(SettingKeys.PRE_SOAK, DeviceParamsVM.preSoak());
    AppStorage.setOrCreate(SettingKeys.STANDSTILL, DeviceParamsVM.standstill());
    AppStorage.setOrCreate(SettingKeys.EXTRACTION, DeviceParamsVM.extraction());
    AppStorage.setOrCreate(SettingKeys.FLOW, DeviceParamsVM.flow());
    AppStorage.setOrCreate(SettingKeys.SAVING, false);
  }

  static draftTempF(): number {
    return SettingVM.number(SettingKeys.TEMP_F, DeviceParamsVM.presetTemperatureF());
  }

  static draftPreSoak(): number {
    return SettingVM.number(SettingKeys.PRE_SOAK, MockConfig.PRE_SOAK_DEFAULT);
  }

  static draftStandstill(): number {
    return SettingVM.number(SettingKeys.STANDSTILL, MockConfig.STANDSTILL_DEFAULT);
  }

  static draftExtraction(): number {
    return SettingVM.number(SettingKeys.EXTRACTION, MockConfig.EXTRACTION_TIME_DEFAULT);
  }

  static draftFlow(): number {
    return SettingVM.number(SettingKeys.FLOW, MockConfig.FLOW_DEFAULT);
  }

  static setDraftTempF(fahrenheit: number): void {
    AppStorage.setOrCreate(SettingKeys.TEMP_F, fahrenheit);
  }

  static setDraftPreSoak(seconds: number): void {
    AppStorage.setOrCreate(SettingKeys.PRE_SOAK, seconds);
  }

  static setDraftStandstill(seconds: number): void {
    AppStorage.setOrCreate(SettingKeys.STANDSTILL, seconds);
  }

  static setDraftExtraction(seconds: number): void {
    AppStorage.setOrCreate(SettingKeys.EXTRACTION, seconds);
  }

  static setDraftFlow(flow: number): void {
    AppStorage.setOrCreate(SettingKeys.FLOW, flow);
  }

  static isSaving(): boolean {
    const value: boolean | undefined = AppStorage.get<boolean>(SettingKeys.SAVING);
    return value === undefined ? false : value;
  }

  /**
   * 保存：未连接/工作中直接拒绝；Mock 延迟后写入并回读校验。
   * 演示注入“参数保存失败”时返回 FAILED，草稿保持不变。
   */
  static async save(): Promise<number> {
    if (!SettingVM.isConnected()) {
      return SaveResult.NOT_CONNECTED;
    }
    if (ControlVM.isWorking()) {
      return SaveResult.WORKING;
    }
    AppStorage.setOrCreate(SettingKeys.SAVING, true);
    try {
      await SettingVM.delay(MockConfig.PARAM_SAVE_MS);
      if (DemoInjection.is(DemoScenario.SAVE_FAIL)) {
        return SaveResult.FAILED;
      }
      const draft: DeviceParams = new DeviceParams(
        SettingVM.draftTempF(),
        SettingVM.draftPreSoak(),
        SettingVM.draftStandstill(),
        SettingVM.draftExtraction(),
        SettingVM.draftFlow(),
        DeviceParamsVM.unit()
      );
      if (DeviceService.isReal()) {
        // 真实设备：先写温度并回读校验，再写工作参数并回读（规格 4.4 第 3、4 步）。
        const tempOk: boolean = await DeviceService.setTemperature(draft.presetTemperatureF);
        if (!tempOk) {
          return SaveResult.FAILED;
        }
        const tempReadBack = await DeviceService.readTempSetting();
        if (tempReadBack !== null &&
          Math.round(tempReadBack.presetF) !== Math.round(draft.presetTemperatureF)) {
          return SaveResult.FAILED;
        }
        const paramsOk: boolean = await DeviceService.setWorkParams(draft.preSoakSeconds,
          draft.standstillSeconds, draft.extractionSeconds, draft.flow);
        if (!paramsOk) {
          return SaveResult.FAILED;
        }
        const paramsReadBack = await DeviceService.readWorkParams();
        if (paramsReadBack !== null &&
          (paramsReadBack.extraction.value !== draft.extractionSeconds ||
            paramsReadBack.soaking.value !== draft.preSoakSeconds ||
            paramsReadBack.standstill.value !== draft.standstillSeconds)) {
          return SaveResult.FAILED;
        }
      }
      DeviceParamsVM.apply(draft);
      await StorageService.saveParams(draft);
      // 回读校验（规格 4.4 第 3、4 步）。
      if (DeviceParamsVM.presetTemperatureF() !== draft.presetTemperatureF ||
        DeviceParamsVM.preSoak() !== draft.preSoakSeconds ||
        DeviceParamsVM.standstill() !== draft.standstillSeconds ||
        DeviceParamsVM.extraction() !== draft.extractionSeconds ||
        DeviceParamsVM.flow() !== draft.flow ||
        DeviceParamsVM.unit() !== draft.unit) {
        return SaveResult.FAILED;
      }
      return SaveResult.OK;
    } catch (error) {
      return SaveResult.FAILED;
    } finally {
      AppStorage.setOrCreate(SettingKeys.SAVING, false);
    }
  }

  /** 恢复默认：确认后写入默认值并重新填充草稿。 */
  static async resetToDefaults(): Promise<number> {
    if (!SettingVM.isConnected()) {
      return ResetResult.NOT_CONNECTED;
    }
    if (ControlVM.isWorking()) {
      return ResetResult.WORKING;
    }
    AppStorage.setOrCreate(SettingKeys.SAVING, true);
    try {
      await SettingVM.delay(MockConfig.RESET_DEFAULT_MS);
      if (DeviceService.isReal()) {
        // 真实设备：先下发 reset 序列，失败即提示失败（规格 4.5）。
        const resetOk: boolean = await DeviceService.resetDevice();
        if (!resetOk) {
          return ResetResult.FAILED;
        }
      }
      DeviceParamsVM.applyDefaults();
      await StorageService.saveParams(defaultDeviceParams());
      SettingVM.begin();
      return ResetResult.OK;
    } catch (error) {
      return ResetResult.FAILED;
    } finally {
      AppStorage.setOrCreate(SettingKeys.SAVING, false);
    }
  }

  /**
   * 清除本地设置（规格 6.7）：清空偏好 → 参数回默认 → 断开 → 回未扫描列表。
   * 调用方负责最后回到导航根。
   */
  static async clearAll(): Promise<void> {
    await DeviceService.disconnect();
    await StorageService.clearAll();
    DeviceParamsVM.applyDefaults();
    DemoInjection.clear();
    DeviceListVM.reset();
    ControlVM.enterStandby();
  }

  private static isConnected(): boolean {
    const value: boolean | undefined = AppStorage.get<boolean>(DeviceKeys.CONNECTED);
    return value === undefined ? false : value;
  }

  private static number(key: string, fallback: number): number {
    const value: number | undefined = AppStorage.get<number>(key);
    return value === undefined ? fallback : value;
  }

  private static delay(milliseconds: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => {
      setTimeout(() => {
        resolve();
      }, milliseconds);
    });
  }
}
