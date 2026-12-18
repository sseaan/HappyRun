import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { DeviceParams, defaultDeviceParams } from '../domain/device-params';

const STORE_NAME: string = 'happyrun_settings';
/** 豆仓单独一个偏好库：清理设备设置时不误删用户咖啡豆记录。 */
const BEAN_STORE_NAME: string = 'happyrun_beans';
const KEY_BEANS: string = 'beans.list';
const KEY_COFFEE_LOGS: string = 'logs.list';
const KEY_PRESET_TEMP_F: string = 'params.presetTempF';
const KEY_PRE_SOAK: string = 'params.preSoak';
const KEY_STANDSTILL: string = 'params.standstill';
const KEY_EXTRACTION: string = 'params.extraction';
const KEY_FLOW: string = 'params.flow';
const KEY_UNIT: string = 'params.unit';
const KEY_LAST_DEVICE_ID: string = 'device.lastId';
const KEY_LAST_DEVICE_NAME: string = 'device.lastName';
const KEY_CUP_STATS: string = 'stats.cups';
const KEY_DEVICE_LIST: string = 'device.list';

/**
 * 本地偏好持久化（M6，规格 6.7）。
 *
 * 只保存：温度单位、工作参数、上次设备；连接态/运行态不落盘。
 * 服务层只负责读写，不依赖页面与 ViewModel。
 */
export class StorageService {
  private static context: common.Context | null = null;
  private static prefs: preferences.Preferences | null = null;
  private static beanPrefs: preferences.Preferences | null = null;

  static init(context: common.Context): void {
    StorageService.context = context;
  }

  /** 供权限申请等需要 Context 的服务复用（可能为 null）。 */
  static appContext(): common.Context | null {
    return StorageService.context;
  }

  /** 拿不到偏好实例时返回 null，由调用方按“无持久化”处理。 */
  private static async store(): Promise<preferences.Preferences | null> {
    if (StorageService.prefs !== null) {
      return StorageService.prefs;
    }
    const context: common.Context | null = StorageService.context;
    if (context === null) {
      return null;
    }
    try {
      const prefs: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
      StorageService.prefs = prefs;
      return prefs;
    } catch (error) {
      return null;
    }
  }

  /** 旧豆仓偏好库：读取失败直接抛出，由调用方按严格失败处理。 */
  private static async beanStore(): Promise<preferences.Preferences> {
    if (StorageService.beanPrefs !== null) {
      return StorageService.beanPrefs;
    }
    const context: common.Context | null = StorageService.context;
    if (context === null) {
      throw new Error('StorageService is not initialized');
    }
    try {
      const prefs: preferences.Preferences = await preferences.getPreferences(context, BEAN_STORE_NAME);
      StorageService.beanPrefs = prefs;
      return prefs;
    } catch (error) {
      throw error as Error;
    }
  }

  /** 严格读取旧偏好库字段：缺键返回 null，读取失败或类型不符抛出。 */
  private static async readLegacyString(store: preferences.Preferences, key: string): Promise<string | null> {
    try {
      const exists: boolean = await store.has(key);
      if (!exists) {
        return null;
      }
      const value: preferences.ValueType = await store.get(key, '');
      if (typeof value !== 'string') {
        throw new Error(`Legacy library field ${key} is not a string`);
      }
      return value;
    } catch (error) {
      throw error as Error;
    }
  }

  /** 读取已保存参数；没有任何记录时返回 null（沿用默认值）。 */
  static async loadParams(): Promise<DeviceParams | null> {
    try {
      const store: preferences.Preferences | null = await StorageService.store();
      if (store === null) {
        return null;
      }
      if (!await store.has(KEY_PRESET_TEMP_F)) {
        return null;
      }
      const defaults: DeviceParams = defaultDeviceParams();
      return new DeviceParams(
        Number(await store.get(KEY_PRESET_TEMP_F, defaults.presetTemperatureF)),
        Number(await store.get(KEY_PRE_SOAK, defaults.preSoakSeconds)),
        Number(await store.get(KEY_STANDSTILL, defaults.standstillSeconds)),
        Number(await store.get(KEY_EXTRACTION, defaults.extractionSeconds)),
        Number(await store.get(KEY_FLOW, defaults.flow)),
        Number(await store.get(KEY_UNIT, defaults.unit))
      );
    } catch (error) {
      return null;
    }
  }

  /** 保存参数与单位（设置页保存/恢复默认后调用）。 */
  static async saveParams(params: DeviceParams): Promise<void> {
    try {
      const store: preferences.Preferences | null = await StorageService.store();
      if (store === null) {
        return;
      }
      await store.put(KEY_PRESET_TEMP_F, params.presetTemperatureF);
      await store.put(KEY_PRE_SOAK, params.preSoakSeconds);
      await store.put(KEY_STANDSTILL, params.standstillSeconds);
      await store.put(KEY_EXTRACTION, params.extractionSeconds);
      await store.put(KEY_FLOW, params.flow);
      await store.put(KEY_UNIT, params.unit);
      await store.flush();
    } catch (error) {
      // 持久化失败不阻塞界面流程。
    }
  }

  /** 记录上次连接的设备。 */
  static async saveLastDevice(deviceId: string, name: string): Promise<void> {
    try {
      const store: preferences.Preferences | null = await StorageService.store();
      if (store === null) {
        return;
      }
      await store.put(KEY_LAST_DEVICE_ID, deviceId);
      await store.put(KEY_LAST_DEVICE_NAME, name);
      await store.flush();
    } catch (error) {
      // 忽略持久化失败。
    }
  }

  /** 已添加设备列表（编码串）。 */
  static async saveDevices(encoded: string): Promise<void> {
    try {
      const store: preferences.Preferences | null = await StorageService.store();
      if (store === null) {
        return;
      }
      await store.put(KEY_DEVICE_LIST, encoded);
      await store.flush();
    } catch (error) {
      // 忽略持久化失败。
    }
  }

  static async loadDevices(): Promise<string | null> {
    try {
      const store: preferences.Preferences | null = await StorageService.store();
      if (store === null) {
        return null;
      }
      if (!await store.has(KEY_DEVICE_LIST)) {
        return null;
      }
      const encoded: string = String(await store.get(KEY_DEVICE_LIST, ''));
      return encoded.length > 0 ? encoded : null;
    } catch (error) {
      return null;
    }
  }

  /** 杯数统计（健康管理）编码串。 */
  static async saveCupStats(encoded: string): Promise<void> {
    try {
      const store: preferences.Preferences | null = await StorageService.store();
      if (store === null) {
        return;
      }
      await store.put(KEY_CUP_STATS, encoded);
      await store.flush();
    } catch (error) {
      // 忽略持久化失败。
    }
  }

  static async loadCupStats(): Promise<string | null> {
    try {
      const store: preferences.Preferences | null = await StorageService.store();
      if (store === null) {
        return null;
      }
      if (!await store.has(KEY_CUP_STATS)) {
        return null;
      }
      return String(await store.get(KEY_CUP_STATS, ''));
    } catch (error) {
      return null;
    }
  }

  /** 旧偏好库豆仓记录（严格读取，缺键 null，读取或类型错误抛出）。 */
  static async loadBeans(): Promise<string | null> {
    const store: preferences.Preferences = await StorageService.beanStore();
    return await StorageService.readLegacyString(store, KEY_BEANS);
  }

  /** 旧偏好库咖啡记录（严格读取，缺键 null，读取或类型错误抛出）。 */
  static async loadCoffeeLogs(): Promise<string | null> {
    const store: preferences.Preferences = await StorageService.beanStore();
    return await StorageService.readLegacyString(store, KEY_COFFEE_LOGS);
  }

  /** 清除本地设置：偏好全部清空（“清除本地设置”，不含豆仓）。 */
  static async clearAll(): Promise<void> {
    try {
      const store: preferences.Preferences | null = await StorageService.store();
      if (store === null) {
        return;
      }
      await store.clear();
      await store.flush();
    } catch (error) {
      // 清除失败时内存态仍会被重置。
    }
  }
}
