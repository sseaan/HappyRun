import {
  DeviceParams,
  isValidPresetTemperature,
  isValidWorkParams
} from '../domain/device-params';
import { AppConfig } from '../domain/app-config';
import { ControlVM } from './ControlVM';
import { DeviceKeys } from './DeviceKeys';
import { DeviceParamsVM } from './DeviceParamsVM';
import { StorageService } from '../services/storage';
import { DeviceListVM } from './DeviceListVM';
import { DeviceService } from '../services/device-service';
import { PcmTempSetting, PcmWorkParams } from '../services/ble/pcm-commands';
import { AppointmentVM } from './AppointmentVM';
import { CupStatsKeys } from './CupStatsVM';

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
 * - 保存/恢复由页面负责遮罩与文案，本类只管下发与回读校验；
 * - 保存与复位互斥，且每次异步返回都要确认仍在同一连接会话与同一设备；
 * - 回读任一空值、非法值或不匹配都必须失败。
 */
export class SettingVM {
  private static operationInFlight: boolean = false;

  /** 进入页面：用已保存参数填充草稿（“重进页面值不丢”）。 */
  static begin(): void {
    AppStorage.setOrCreate(SettingKeys.TEMP_F, DeviceParamsVM.presetTemperatureF());
    AppStorage.setOrCreate(SettingKeys.PRE_SOAK, DeviceParamsVM.preSoak());
    AppStorage.setOrCreate(SettingKeys.STANDSTILL, DeviceParamsVM.standstill());
    AppStorage.setOrCreate(SettingKeys.EXTRACTION, DeviceParamsVM.extraction());
    AppStorage.setOrCreate(SettingKeys.FLOW, DeviceParamsVM.flow());
    AppStorage.setOrCreate(SettingKeys.SAVING, SettingVM.operationInFlight);
  }

  static draftTempF(): number {
    return SettingVM.number(SettingKeys.TEMP_F, DeviceParamsVM.presetTemperatureF());
  }

  static draftPreSoak(): number {
    return SettingVM.number(SettingKeys.PRE_SOAK, DeviceParamsVM.preSoak());
  }

  static draftStandstill(): number {
    return SettingVM.number(SettingKeys.STANDSTILL, DeviceParamsVM.standstill());
  }

  static draftExtraction(): number {
    return SettingVM.number(SettingKeys.EXTRACTION, DeviceParamsVM.extraction());
  }

  static draftFlow(): number {
    return SettingVM.number(SettingKeys.FLOW, DeviceParamsVM.flow());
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

  private static draft(): DeviceParams {
    return new DeviceParams(
      SettingVM.draftTempF(),
      SettingVM.draftPreSoak(),
      SettingVM.draftStandstill(),
      SettingVM.draftExtraction(),
      SettingVM.draftFlow(),
      DeviceParamsVM.unit()
    );
  }

  private static validDraft(draft: DeviceParams): boolean {
    return isValidPresetTemperature(draft.presetTemperatureF) &&
      isValidWorkParams(draft.preSoakSeconds, draft.standstillSeconds,
        draft.extractionSeconds, draft.flow);
  }

  private static sameOperation(session: number, deviceId: string): boolean {
    if (deviceId.length === 0 || !SettingVM.isConnected() || ControlVM.isWorking()) {
      return false;
    }
    const link = DeviceService.link();
    return link.isConnected() &&
      link.hasFreshState() &&
      ControlVM.errorCode() === 0 &&
      link.sessionId() === session &&
      DeviceListVM.connectedId() === deviceId;
  }

  /**
   * 保存：未连接/工作中直接拒绝；先校验输入，再写温度并回读，再写工作参数并回读。
   */
  static async save(): Promise<number> {
    if (!SettingVM.isConnected()) {
      return SaveResult.NOT_CONNECTED;
    }
    if (ControlVM.isWorking()) {
      return SaveResult.WORKING;
    }
    if (SettingVM.operationInFlight) {
      return SaveResult.FAILED;
    }
    const draft: DeviceParams = SettingVM.draft();
    if (!SettingVM.validDraft(draft)) {
      return SaveResult.FAILED;
    }
    SettingVM.operationInFlight = true;
    AppStorage.setOrCreate(SettingKeys.SAVING, true);
    const session: number = DeviceService.link().sessionId();
    const deviceId: string = DeviceListVM.connectedId();
    try {
      if (!SettingVM.sameOperation(session, deviceId)) {
        return SaveResult.FAILED;
      }
      // 先写温度并回读校验，再写工作参数并回读（规格 4.4 第 3、4 步）。
      const tempOk: boolean = await DeviceService.setTemperature(draft.presetTemperatureF);
      if (!tempOk || !SettingVM.sameOperation(session, deviceId)) {
        return SaveResult.FAILED;
      }
      const tempReadBack = await DeviceService.readTempSetting();
      if (!SettingVM.sameOperation(session, deviceId)) {
        return SaveResult.FAILED;
      }
      if (tempReadBack === null ||
        tempReadBack.presetF !== draft.presetTemperatureF) {
        return SaveResult.FAILED;
      }
      const paramsOk: boolean = await DeviceService.setWorkParams(draft.preSoakSeconds,
        draft.standstillSeconds, draft.extractionSeconds, draft.flow);
      if (!paramsOk || !SettingVM.sameOperation(session, deviceId)) {
        return SaveResult.FAILED;
      }
      const paramsReadBack = await DeviceService.readWorkParams();
      if (!SettingVM.sameOperation(session, deviceId)) {
        return SaveResult.FAILED;
      }
      if (paramsReadBack === null ||
        paramsReadBack.extractionSeconds !== draft.extractionSeconds ||
        paramsReadBack.preSoakSeconds !== draft.preSoakSeconds ||
        paramsReadBack.standstillSeconds !== draft.standstillSeconds ||
        paramsReadBack.flow !== draft.flow) {
        return SaveResult.FAILED;
      }
      if (!SettingVM.sameOperation(session, deviceId)) {
        return SaveResult.FAILED;
      }
      await StorageService.saveParams(draft);
      if (!SettingVM.sameOperation(session, deviceId)) {
        return SaveResult.FAILED;
      }
      DeviceParamsVM.apply(draft);
      return SaveResult.OK;
    } catch (error) {
      return SaveResult.FAILED;
    } finally {
      SettingVM.operationInFlight = false;
      AppStorage.setOrCreate(SettingKeys.SAVING, false);
    }
  }

  /** 恢复默认：确认后下发复位，重新读回有效的设备实际参数再写回并刷新草稿。 */
  static async resetToDefaults(): Promise<number> {
    if (!SettingVM.isConnected()) {
      return ResetResult.NOT_CONNECTED;
    }
    if (ControlVM.isWorking()) {
      return ResetResult.WORKING;
    }
    if (SettingVM.operationInFlight) {
      return ResetResult.FAILED;
    }
    SettingVM.operationInFlight = true;
    AppStorage.setOrCreate(SettingKeys.SAVING, true);
    const session: number = DeviceService.link().sessionId();
    const deviceId: string = DeviceListVM.connectedId();
    const unit: number = DeviceParamsVM.unit();
    try {
      if (!SettingVM.sameOperation(session, deviceId)) {
        return ResetResult.FAILED;
      }
      // 先下发 reset 序列，失败即提示失败（规格 4.5）。
      const resetOk: boolean = await DeviceService.resetDevice();
      if (!resetOk || !SettingVM.sameOperation(session, deviceId)) {
        return ResetResult.FAILED;
      }
      // 复位后必须重新读回设备实际参数，不能用本地默认值冒充。
      const temp: PcmTempSetting | null = await DeviceService.readTempSetting();
      if (!SettingVM.sameOperation(session, deviceId)) {
        return ResetResult.FAILED;
      }
      if (temp === null || !isValidPresetTemperature(temp.presetF) ||
        temp.presetF < temp.minF || temp.presetF > temp.maxF) {
        return ResetResult.FAILED;
      }
      const work: PcmWorkParams | null = await DeviceService.readWorkParams();
      if (!SettingVM.sameOperation(session, deviceId)) {
        return ResetResult.FAILED;
      }
      if (work === null || !isValidWorkParams(work.preSoakSeconds, work.standstillSeconds,
        work.extractionSeconds, work.flow)) {
        return ResetResult.FAILED;
      }
      const actual: DeviceParams = new DeviceParams(
        temp.presetF,
        work.preSoakSeconds,
        work.standstillSeconds,
        work.extractionSeconds,
        work.flow,
        unit
      );
      if (!SettingVM.validDraft(actual)) {
        return ResetResult.FAILED;
      }
      await StorageService.saveParams(actual);
      if (!SettingVM.sameOperation(session, deviceId)) {
        return ResetResult.FAILED;
      }
      DeviceParamsVM.apply(actual);
      SettingVM.begin();
      return ResetResult.OK;
    } catch (error) {
      return ResetResult.FAILED;
    } finally {
      SettingVM.operationInFlight = false;
      AppStorage.setOrCreate(SettingKeys.SAVING, false);
    }
  }

  /**
   * 清除本地设置（规格 6.7）：清空偏好 → 参数回默认 → 断开 → 回未扫描列表。
   * 预约与杯数一并清除；调用方负责最后回到导航根。
   */
  static async clearAll(): Promise<void> {
    AppointmentVM.clear();
    await DeviceService.disconnect();
    await StorageService.clearAll();
    AppStorage.setOrCreate(CupStatsKeys.DATA, '');
    DeviceParamsVM.applyDefaults();
    DeviceListVM.reset();
    ControlVM.enterStandby();
  }

  private static isConnected(): boolean {
    const value: boolean | undefined = AppStorage.get<boolean>(DeviceKeys.CONNECTED);
    return value === true && DeviceService.link().isConnected();
  }

  private static number(key: string, fallback: number): number {
    const value: number | undefined = AppStorage.get<number>(key);
    return value === undefined ? fallback : value;
  }
}
