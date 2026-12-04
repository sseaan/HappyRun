/**
 * PCM 命令包（PcmBlePack）命令号与负载编解码。
 *
 * 证据级别：
 * - 命令号 A：来自对象快照 `Obj!BleCommand@…` 的 `off_8` 整数，并与
 *   `pcm_device_comand_pack.dart` 各静态方法的引用逐一对应；
 * - 负载布局 A/B：来自 `PcmDevice._onGet*` 的字节下标（A），
 *   写方向字节顺序在部分命令上仍是 B（无实机回环验证）。
 */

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
  /** 工作参数收尾包；`reset()` 时带 6 字节负载（B）。 */
  static readonly WORK_PARAM_TAIL: number = 0x20;
  static readonly SET_APPOINTMENT: number = 0x23;
  static readonly GET_APPOINTMENT: number = 0x24;
  /** 未在本次提取中定位语义的保留命令（B）。 */
  static readonly RESERVED_A0: number = 0xa0;
}

/**
 * 设备侧工作模式（A：hotExtraction=0 / hotWater=1 / onlyExtraction=2）。
 *
 * 与界面语义 `WorkMode`（hotWater=0 / hotExtraction=1 / extraction=2）**数值不同**，
 * 必须显式转换，不能互相直传（规格 §3 的注意事项）。
 */
export enum PcmMode {
  HOT_EXTRACTION = 0,
  HOT_WATER = 1,
  ONLY_EXTRACTION = 2
}

/** WorkMode → PcmMode（A：枚举数值来自对象快照）。 */
export function toPcmMode(workMode: number): number {
  if (workMode === 0) {
    // UI 的“加热”= 设备侧 hotWater
    return PcmMode.HOT_WATER;
  }
  if (workMode === 2) {
    // UI 的“萃取”= 设备侧 onlyExtraction
    return PcmMode.ONLY_EXTRACTION;
  }
  return PcmMode.HOT_EXTRACTION;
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

/** 设备状态回包（A：`_onGetDeviceState` 的字节下标 1–5）。 */
export class PcmDeviceSnapshot {
  readonly battery: number;
  readonly chargeState: number;
  readonly temperatureF: number;
  readonly state: number;
  readonly errorCode: number;

  constructor(battery: number, chargeState: number, temperatureF: number, state: number,
    errorCode: number) {
    this.battery = battery;
    this.chargeState = chargeState;
    this.temperatureF = temperatureF;
    this.state = state;
    this.errorCode = errorCode;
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

/** 三段时间参数（min / max / 当前值）。 */
export class PcmTimeParam {
  readonly min: number;
  readonly max: number;
  readonly value: number;

  constructor(min: number, max: number, value: number) {
    this.min = min;
    this.max = max;
    this.value = value;
  }
}

/** 工作参数回包（B：按 `_onGetDeviceWorkParam` 的 12 字节分组推定）。 */
export class PcmWorkParams {
  readonly extraction: PcmTimeParam;
  readonly soaking: PcmTimeParam;
  readonly standstill: PcmTimeParam;
  readonly pressureMin: number;
  readonly pressureMax: number;

  constructor(extraction: PcmTimeParam, soaking: PcmTimeParam, standstill: PcmTimeParam,
    pressureMin: number, pressureMax: number) {
    this.extraction = extraction;
    this.soaking = soaking;
    this.standstill = standstill;
    this.pressureMin = pressureMin;
    this.pressureMax = pressureMax;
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

  static readAppointment(): PcmPacket {
    return new PcmPacket(PcmCommandId.GET_APPOINTMENT, []);
  }

  static readCups(): PcmPacket {
    return new PcmPacket(PcmCommandId.GET_CUPS, []);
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
  static setTime(date: Date): PcmPacket {
    return new PcmPacket(PcmCommandId.SET_TIME, [
      date.getFullYear() % 100,
      date.getMonth() + 1,
      date.getDate(),
      date.getHours(),
      date.getMinutes(),
      date.getSeconds(),
      date.getDay() === 0 ? 7 : date.getDay()
    ]);
  }

  /** 设置预设温度（A：1 字节，模型单位华氏）。 */
  static setTemperature(fahrenheit: number): PcmPacket {
    return new PcmPacket(PcmCommandId.SET_TEMP_SETTING, [Math.round(fahrenheit) & 0xff]);
  }

  /**
   * 设置工作状态（A 命令号 / B 负载）：`[PcmMode, 开关]`。
   * 入参必须是设备侧 `PcmMode`（用 toPcmMode 从界面 WorkMode 转换）。
   */
  static setWorkState(pcmMode: number, running: boolean): PcmPacket {
    return new PcmPacket(PcmCommandId.SET_WORK_STATE, [pcmMode & 0xff, running ? 1 : 0]);
  }

  /**
   * 设置工作参数（A 命令号 0x18，B 负载）：`[预浸泡, 停顿, 萃取时间, 流速]`。
   * 原应用随后还会补发一条空负载的 0x20 包收尾。
   */
  static setWorkParams(preSoakSeconds: number, standstillSeconds: number,
    extractionSeconds: number, flow: number): PcmPacket[] {
    return [
      new PcmPacket(PcmCommandId.SET_WORK_PARAM, [
        preSoakSeconds & 0xff,
        standstillSeconds & 0xff,
        extractionSeconds & 0xff,
        flow & 0xff
      ]),
      new PcmPacket(PcmCommandId.WORK_PARAM_TAIL, [])
    ];
  }

  static reset(): PcmPacket[] {
    return [
      new PcmPacket(PcmCommandId.WORK_PARAM_TAIL, [0, 0, 0, 0, 0, 0]),
      new PcmPacket(PcmCommandId.SET_APPOINTMENT, [0, 0])
    ];
  }

  // —— 解析类 ——

  /** 设备状态：`[?, 电量, 充电态, 温度(℉), 工作状态, 错误码, …]`（A）。 */
  static parseDeviceState(payload: number[]): PcmDeviceSnapshot | null {
    if (payload.length < 6) {
      return null;
    }
    return new PcmDeviceSnapshot(payload[1], payload[2], payload[3], payload[4], payload[5]);
  }

  /** 温度设置：`[最低℉, 最高℉, 预设℉]`（A）。 */
  static parseTempSetting(payload: number[]): PcmTempSetting | null {
    if (payload.length < 3) {
      return null;
    }
    return new PcmTempSetting(payload[0], payload[1], payload[2]);
  }

  /** 工作参数：12 字节，三段 (min,max,value) + 流速上下限（B）。 */
  static parseWorkParams(payload: number[]): PcmWorkParams | null {
    if (payload.length < 12) {
      return null;
    }
    return new PcmWorkParams(
      new PcmTimeParam(payload[1], payload[2], payload[3]),
      new PcmTimeParam(payload[4], payload[5], payload[6]),
      new PcmTimeParam(payload[7], payload[8], payload[9]),
      payload[10],
      payload[11]
    );
  }
}
