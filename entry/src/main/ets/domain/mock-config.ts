/**
 * 全部演示数值的唯一来源（docs/prototype.md 第 8 节）。
 *
 * 约束：
 * - 这里没有任何“真实设备规格”的暗示，数值只用于本地模拟；
 * - 页面 / ViewModel 不允许写字面量数值，一律引用本文件；
 * - 温度以摄氏度维护，模型内部按规格用华氏存储的换算放在 domain/device-params；
 * - 时长统一用毫秒，倒计时用秒。
 */
export class MockConfig {
  // —— 唯一 Mock 设备 ——
  static readonly DEVICE_ID: string = 'mock-pcm03s-max';
  static readonly DEVICE_NAME: string = 'PCM03S-MAX';
  static readonly HARDWARE_MODEL: string = 'PCM03S-MAX';
  static readonly FIRMWARE_VERSION: string = '1.0.7';
  static readonly BATTERY_INITIAL: number = 80;
  static readonly BATTERY_CHARGING: boolean = false;
  /** 运行模拟中每秒下降的电量百分比。 */
  static readonly BATTERY_DRAIN_PER_SECOND: number = 0.6;

  // —— 温度（模型单位华氏，A：DeviceMaxMinValue = 100 / 208 华氏）——
  static readonly TEMP_MIN_F: number = 100;
  static readonly TEMP_MAX_F: number = 208;
  /** 摄氏度显示上下限（100℉ ≈ 38℃，208℉ ≈ 98℃）。 */
  static readonly TEMP_MIN_C: number = 38;
  static readonly TEMP_MAX_C: number = 98;
  static readonly TEMP_STEP_C: number = 1;
  static readonly TEMP_DEFAULT_C: number = 60;
  /** 待机/刚上电时的环境温度（仅演示）。 */
  static readonly AMBIENT_TEMP_C: number = 25;
  /** 运行模拟中每秒逼近目标温度的量（℃）。 */
  static readonly TEMP_RISE_PER_SECOND_C: number = 1.0;

  // —— 工作参数（范围 / 步进 / 默认值）——
  static readonly PRE_SOAK_MIN: number = 0;
  static readonly PRE_SOAK_MAX: number = 20;
  static readonly PRE_SOAK_STEP: number = 1;
  static readonly PRE_SOAK_DEFAULT: number = 0;

  static readonly STANDSTILL_MIN: number = 0;
  static readonly STANDSTILL_MAX: number = 20;
  static readonly STANDSTILL_STEP: number = 1;
  static readonly STANDSTILL_DEFAULT: number = 0;

  static readonly EXTRACTION_TIME_MIN: number = 30;
  static readonly EXTRACTION_TIME_MAX: number = 360;
  static readonly EXTRACTION_TIME_STEP: number = 10;
  static readonly EXTRACTION_TIME_DEFAULT: number = 30;

  static readonly FLOW_MIN: number = 0;
  static readonly FLOW_MAX: number = 4;
  static readonly FLOW_STEP: number = 1;
  static readonly FLOW_DEFAULT: number = 0;

  // —— 时序（ms）——
  static readonly SCAN_DURATION_MS: number = 1200;
  static readonly CONNECT_DURATION_MS: number = 800;
  static readonly INIT_DURATION_MS: number = 800;
  static readonly TEMP_SUBMIT_MS: number = 300;
  static readonly PARAM_SAVE_MS: number = 400;
  static readonly RESET_DEFAULT_MS: number = 600;
  static readonly DISCONNECT_DURATION_MS: number = 500;
  static readonly TICK_INTERVAL_MS: number = 1000;
  static readonly APPOINTMENT_CHECK_MS: number = 10000;

  // —— 默认单位 ——
  static readonly DEFAULT_UNIT_IS_CELSIUS: boolean = true;

  // —— 低电量提示 ——
  static readonly LOW_BATTERY_PERCENT: number = 18;
}
