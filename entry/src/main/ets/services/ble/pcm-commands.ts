/**
 * PCM 命令包（PcmBlePack）命令号与负载编解码。
 *
 * 证据级别：
 * - 命令号 A：来自对象快照 `Obj!BleCommand@…` 的 `off_8` 整数，并与
 *   `pcm_device_comand_pack.dart` 各静态方法的引用逐一对应；
 * - 负载布局 A/B：来自 `PcmDevice._onGet*` 的字节下标（A），
 *   写方向字节顺序在部分命令上仍是 B（无实机回环验证）。
 */

import { isValidPresetTemperature, isValidWorkParams } from '../../domain/device-params';

/** 命令号（A）。 */
export class PcmCommandId {
  static readonly DEVICE_STATE: number = 0x00;
  static readonly SET_WORK_STATE: number = 0x02;
  static readonly SET_TIME: number = 0x04;
  static readonly GET_CUPS: number = 0x06;
  static readonly GET_DEVICE_INFO: number = 0x08;
  static readonly GET_TEMP_SETTING: number = 0x15;
  static readonly SET_TEMP_SETTING: number = 0x16;
  /** 读工作参数（A：`PcmBlePack.getDeviceWorkParam`）。 */
  static readonly GET_WORK_PARAM: number = 0x17;
  static readonly SET_WORK_PARAM: number = 0x18;
  /** 读今日杯数（A：`PcmBlePack.getTodayCups`）。 */
  static readonly GET_TODAY_CUPS: number = 0x19;
  /** 复位包：保存参数后不再发送；仅 `reset()` 时带 6 字节 0（B）。 */
  static readonly WORK_PARAM_TAIL: number = 0x20;
  static readonly SET_APPOINTMENT: number = 0x23;
  static readonly GET_APPOINTMENT: number = 0x24;
  /** 未在本次提取中定位语义的保留命令（B）。 */
  static readonly RESERVED_A0: number = 0xa0;
}

/**
 * 设备侧工作模式（`0x02` 首个负载字节，真机 + CeraLib 抓包确认）：
 *   0 = 仅加热（HEAT）
 *   1 = 加热后萃取（HEAT_AND_EXTRACT）
 *   2 = 仅萃取（EXTRACT）
 *
 * 与界面语义 `WorkMode`（hotWater=0 / hotExtraction=1 / extraction=2）数值顺序一致，
 * 但仍显式转换：预约模式的字节顺序不同（0=加热萃取、1=加热、2=萃取），不能复用。
 */
export enum BrewMode {
  HEAT = 0,
  HEAT_AND_EXTRACT = 1,
  ONLY_EXTRACTION = 2
}

/** WorkMode → BrewMode（真机/CeraLib：0=加热、1=加热萃取、2=仅萃取）。 */
export function toBrewMode(workMode: number): number {
  if (workMode === 0) {
    return BrewMode.HEAT;
  }
  if (workMode === 2) {
    return BrewMode.ONLY_EXTRACTION;
  }
  return BrewMode.HEAT_AND_EXTRACT;
}

/** 待发送的一条命令（帧头由 link 按协议模式补）。 */
export class PcmPacket {
  readonly command: number;
  readonly payload: number[];

  constructor(command: number, payload: number[]) {
    this.command = command;
    this.payload = payload;
  }
}

/**
 * 设备状态回包（真机实测 + 第三方 Web 控制器实现一致）。
 *
 * 注意：该回包**没有充电态字段**。首字节恒为 0x01，拔电/充电时都相同，
 * 不能用作 ChargeState（早期实现据此显示“充电中”是错的）。
 */
export class PcmDeviceSnapshot {
  /** 电量百分比（下标 1）。 */
  readonly battery: number;
  /** 当前水温（**摄氏度**，下标 3；真机实测 0x22 = 34℃）。 */
  readonly temperatureC: number;
  readonly state: number;
  readonly errorCode: number;

  constructor(battery: number, temperatureC: number, state: number, errorCode: number) {
    this.battery = battery;
    this.temperatureC = temperatureC;
    this.state = state;
    this.errorCode = errorCode;
  }
}

/**
 * 设备信息（0x08 回包，真机实测两段分片合并后）：
 *   25 | 05 "0.0.2" | 05 "0.0.2" | 0a "PCM03SMAXP" | 09 00 00 00 00 00
 * 即「总长 + 若干 `长度前缀字符串`」，按顺序是 固件版本 / 硬件版本 / 型号。
 */
export class PcmDeviceInfo {
  readonly firmware: string;
  readonly hardware: string;
  readonly model: string;

  constructor(firmware: string, hardware: string, model: string) {
    this.firmware = firmware;
    this.hardware = hardware;
    this.model = model;
  }
}

/** 温度设置回包（A：`_onGetTempSetting` 的字节 0/1/2）。 */
export class PcmTempSetting {
  readonly minF: number;
  readonly maxF: number;
  readonly presetF: number;

  constructor(minF: number, maxF: number, presetF: number) {
    this.minF = minF;
    this.maxF = maxF;
    this.presetF = presetF;
  }
}

/**
 * 工作参数回读（0x17，真机 + 第三方 Web 控制器 / CeraLib 一致）：
 *   `[流速, 预浸, 0, 0x0a, 停顿, 0, 0x0a, 萃取, …]`
 * 即流速、预浸在头部，停顿在 [4]，萃取在 [7]；其余字节原样保留不解析。
 */
export class PcmWorkParams {
  readonly flow: number;
  readonly preSoakSeconds: number;
  readonly standstillSeconds: number;
  readonly extractionSeconds: number;

  constructor(flow: number, preSoakSeconds: number, standstillSeconds: number,
    extractionSeconds: number) {
    this.flow = flow;
    this.preSoakSeconds = preSoakSeconds;
    this.standstillSeconds = standstillSeconds;
    this.extractionSeconds = extractionSeconds;
  }
}

/** 命令构造与解析（纯函数，不依赖平台 API）。 */
export class PcmCommands {
  // —— 读取类（均为空负载，A）——
  static readDeviceState(): PcmPacket {
    return new PcmPacket(PcmCommandId.DEVICE_STATE, []);
  }

  static readDeviceInfo(): PcmPacket {
    return new PcmPacket(PcmCommandId.GET_DEVICE_INFO, []);
  }

  static readTempSetting(): PcmPacket {
    return new PcmPacket(PcmCommandId.GET_TEMP_SETTING, []);
  }

  static readTodayCups(): PcmPacket {
    return new PcmPacket(PcmCommandId.GET_TODAY_CUPS, []);
  }

  static readWorkParams(): PcmPacket {
    return new PcmPacket(PcmCommandId.GET_WORK_PARAM, []);
  }

  // —— 写入类 ——

  /**
   * 时间同步（A 命令号，B 负载）：7 字节，
   * `[年, 月, 日, 时, 分, 秒, 星期]`；连接初始化时先发此包作为时间戳握手，
   * 失败即 `DeviceConnectionFailure.timestampTimeout`。
   */
  /**
   * 时间包。
   * 真机实测（官方 App 抓包 2026-12-06 16:40:10 周日）：
   *   payload = [0x07, 0x0c, 0x06, 0x06, 0x10, 0x28, 0x0a]
   *   → [星期(1-7，周日=7), 月, 日, 年-2020, 时, 分, 秒]
   * 旧实现按 [年%100, 月, 日, 时, 分, 秒, 星期] 排，设备会静默不认。
   */
  static setTime(date: Date): PcmPacket {
    return new PcmPacket(PcmCommandId.SET_TIME, [
      date.getDay() === 0 ? 7 : date.getDay(),
      date.getMonth() + 1,
      date.getDate(),
      date.getFullYear() - 2020,
      date.getHours(),
      date.getMinutes(),
      date.getSeconds()
    ]);
  }

  /** 设置预设温度（A：1 字节，模型单位华氏）。 */
  static setTemperature(fahrenheit: number): PcmPacket {
    if (!isValidPresetTemperature(fahrenheit)) {
      throw new RangeError('Invalid preset temperature');
    }
    return new PcmPacket(PcmCommandId.SET_TEMP_SETTING, [fahrenheit]);
  }

  /**
   * 设置工作状态（A 命令号 / B 负载）：`[BrewMode, 开关]`。
   * 入参必须是设备侧 `BrewMode`（用 toBrewMode 从界面 WorkMode 转换）。
   */
  static setWorkState(brewMode: number, running: boolean): PcmPacket {
    return new PcmPacket(PcmCommandId.SET_WORK_STATE, [brewMode & 0xff, running ? 1 : 0]);
  }

  /**
   * 设置工作参数（0x18）：`[流速, 预浸, 停顿, 萃取]`。
   * 依据第三方 Web 控制器 v1.2.0 / CeraLib 的写负载顺序（真机验证）；
   * 官方 App 保存后直接发 0x17 回读，不需要额外的 0x20 收尾帧。
   */
  static setWorkParams(preSoakSeconds: number, standstillSeconds: number,
    extractionSeconds: number, flow: number): PcmPacket[] {
    if (!isValidWorkParams(preSoakSeconds, standstillSeconds, extractionSeconds, flow)) {
      return [];
    }
    return [new PcmPacket(PcmCommandId.SET_WORK_PARAM, [flow, preSoakSeconds, standstillSeconds, extractionSeconds])];
  }

  static reset(): PcmPacket[] {
    return [
      new PcmPacket(PcmCommandId.WORK_PARAM_TAIL, [0, 0, 0, 0, 0, 0]),
      new PcmPacket(PcmCommandId.SET_APPOINTMENT, [0, 0])
    ];
  }

  // —— 解析类 ——

  /**
   * 设备状态回包（真机实测 `7e 00 0b c5 00 01 55 c4 22 00 00`，
   * 与第三方 Web 控制器 v1.2.0 的 `onData` 解析一致）：
   *   [0] 固定 0x01（**不是充电态**：未充电与充电时都上报 0x01）
   *   [1] 电量百分比（0x55 = 85%）
   *   [2] 机型相关字节（本机 0xc4，未用于界面；不解析为充电态）
   *   [3] 当前水温（**℃**，0x22 = 34）
   *   [4] 工作状态（0 = 空闲/待机）
   *   [5] 错误码
   * 回包没有可用的充电态字段，界面不得显示“充电中”。
   */
  static parseDeviceState(payload: number[]): PcmDeviceSnapshot | null {
    if (payload.length < 6) {
      return null;
    }
    const battery: number = payload[1];
    const state: number = payload[4];
    if (battery < 0 || battery > 100 || state < 0 || state > 6) {
      return null;
    }
    return new PcmDeviceSnapshot(battery, payload[3], state, payload[5]);
  }

  /** 温度设置：`[最低℉, 最高℉, 预设℉]`（A）。 */
  static parseTempSetting(payload: number[]): PcmTempSetting | null {
    if (payload.length !== 3 || !isValidPresetTemperature(payload[2]) ||
      payload[2] < payload[0] || payload[2] > payload[1]) {
      return null;
    }
    return new PcmTempSetting(payload[0], payload[1], payload[2]);
  }

  /**
   * 解析 0x08 设备信息：跳过首字节总长，然后按 `长度前缀 + ASCII` 逐个取字符串。
   * 缺少字符串时用已有字段兜底，保证界面不会空白。
   */
  static parseDeviceInfo(payload: number[]): PcmDeviceInfo | null {
    if (payload.length < 3) {
      return null;
    }
    const strings: string[] = [];
    let index: number = 0;
    // 首字节是「后面字段的总长度」：能对上才跳过（真机为 0x19 = 25）。
    if (payload[0] === payload.length - 5) {
      index = 1;
    }
    while (index < payload.length) {
      const length: number = payload[index];
      if (length === 0 || index + 1 + length > payload.length) {
        break;
      }
      let text: string = '';
      let printable: boolean = true;
      for (let cursor = index + 1; cursor <= index + length; cursor++) {
        const code: number = payload[cursor];
        if (code < 0x20 || code > 0x7e) {
          printable = false;
          break;
        }
        text += String.fromCharCode(code);
      }
      if (!printable) {
        break;
      }
      strings.push(text);
      index += length + 1;
    }
    const firmware: string = strings.length > 0 ? strings[0] : '';
    const hardware: string = strings.length > 1 ? strings[1] : '';
    const model: string = strings.length > 2 ? strings[2] : '';
    if (firmware.length === 0 && hardware.length === 0 && model.length === 0) {
      return null;
    }
    return new PcmDeviceInfo(firmware, hardware, model);
  }

  /**
   * 工作参数：`[流速, 预浸, 0, 0x0a, 停顿, 0, 0x0a, 萃取, …]`（真机 + 第三方 Web 控制器）。
   * 旧实现把 12 字节按三段 (min,max,value) 分组，与设备实际布局不符。
   */
  static parseWorkParams(payload: number[]): PcmWorkParams | null {
    // Web v1.2.0 接受至少 17 字节，本机型按已知 12 字节负载严格校验。
    if (payload.length !== 12 || !isValidWorkParams(payload[1], payload[4], payload[7], payload[0])) {
      return null;
    }
    return new PcmWorkParams(payload[0], payload[1], payload[4], payload[7]);
  }
}
