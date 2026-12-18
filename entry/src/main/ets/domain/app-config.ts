/**
 * 设备相关的固定配置（界面范围 / 步进 / 默认值 / 阈值）。
 *
 * 只放"设备规格与界面约束"，不放任何演示数值；
 * 运行态数值（温度/电量/状态/固件版本）一律来自设备回包。
 */
export class AppConfig {
  // —— 温度（模型单位华氏；真机 0x15 回包 min=100℉、max=204℉）——
  static readonly TEMP_MIN_F: number = 100;
  static readonly TEMP_MAX_F: number = 204;
  /** 摄氏度显示上下限（100℉ ≈ 38℃，204℉ ≈ 95℃）。 */
  static readonly TEMP_MIN_C: number = 38;
  static readonly TEMP_MAX_C: number = 95;
  static readonly TEMP_STEP_C: number = 1;
  static readonly TEMP_DEFAULT_C: number = 60;

  // —— 工作参数（范围 / 步进 / 默认值，来自设备 0x17 回包）——
  static readonly PRE_SOAK_MIN: number = 0;
  static readonly PRE_SOAK_MAX: number = 10;
  static readonly PRE_SOAK_STEP: number = 1;
  static readonly PRE_SOAK_DEFAULT: number = 0;

  static readonly STANDSTILL_MIN: number = 0;
  static readonly STANDSTILL_MAX: number = 10;
  static readonly STANDSTILL_STEP: number = 1;
  static readonly STANDSTILL_DEFAULT: number = 0;

  static readonly EXTRACTION_TIME_MIN: number = 30;
  // 0x18 用单字节表示秒数，250 是可编码的最高 10 秒档。
  static readonly EXTRACTION_TIME_MAX: number = 250;
  static readonly EXTRACTION_TIME_STEP: number = 10;
  static readonly EXTRACTION_TIME_DEFAULT: number = 30;

  static readonly FLOW_MIN: number = 1;
  static readonly FLOW_MAX: number = 15;
  static readonly FLOW_STEP: number = 1;
  /** 设备原生中位档（第三方 Web 控制器 / CeraLib 实测默认 8）。 */
  static readonly FLOW_DEFAULT: number = 8;

  // —— 时序（ms）——
  static readonly APPOINTMENT_CHECK_MS: number = 10000;

  // —— 默认单位 ——
  static readonly DEFAULT_UNIT_IS_CELSIUS: boolean = true;

  // —— 低电量提示 ——
  static readonly LOW_BATTERY_PERCENT: number = 18;
}
