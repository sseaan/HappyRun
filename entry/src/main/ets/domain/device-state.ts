/**
 * 设备状态与迁移（行为依据：docs/prototype.md 第 2、5 节）。
 *
 * 枚举数值与逆向后端一致，便于和证据对照；界面层只使用语义名称。
 * 迁移函数保持纯函数，页面与 ViewModel 不自行推导状态。
 */

/** 工作模式（规格 2.1）。界面顺序固定为 加热萃取 / 萃取 / 加热。 */
export enum WorkMode {
  HOT_WATER = 0,
  HOT_EXTRACTION = 1,
  EXTRACTION = 2
}

/** 设备状态（规格 2.2），共 7 项。 */
export enum PcmDeviceState {
  STANDBY = 0,
  HOT_EXTRACTIONING = 1,
  HOT_EXTRACTION_COMPLETE = 2,
  COLD_EXTRACTIONING = 3,
  COLD_EXTRACTION_COMPLETE = 4,
  HOT_WATERING = 5,
  HOT_WATER_COMPLETE = 6
}

/** 只有 1 / 3 / 5 视为工作中；完成态可以直接再次开始。 */
export function isWorkingState(state: number): boolean {
  return state === PcmDeviceState.HOT_EXTRACTIONING ||
    state === PcmDeviceState.COLD_EXTRACTIONING ||
    state === PcmDeviceState.HOT_WATERING;
}

/** setWorkState(true, mode) 的状态映射（规格 5.2）。 */
export function runStateOfMode(mode: number): PcmDeviceState {
  if (mode === WorkMode.HOT_WATER) {
    return PcmDeviceState.HOT_WATERING;
  }
  if (mode === WorkMode.EXTRACTION) {
    return PcmDeviceState.COLD_EXTRACTIONING;
  }
  return PcmDeviceState.HOT_EXTRACTIONING;
}

/** 工作中收到完成 → 对应完成态（规格 5.2）。 */
export function completeStateOfRunning(state: number): PcmDeviceState {
  if (state === PcmDeviceState.HOT_EXTRACTIONING) {
    return PcmDeviceState.HOT_EXTRACTION_COMPLETE;
  }
  if (state === PcmDeviceState.COLD_EXTRACTIONING) {
    return PcmDeviceState.COLD_EXTRACTION_COMPLETE;
  }
  return PcmDeviceState.HOT_WATER_COMPLETE;
}

/** 完成态（非工作态且不是待机）。 */
export function isCompleteState(state: number): boolean {
  return state === PcmDeviceState.HOT_EXTRACTION_COMPLETE ||
    state === PcmDeviceState.COLD_EXTRACTION_COMPLETE ||
    state === PcmDeviceState.HOT_WATER_COMPLETE;
}

/** 停止时按当前状态反推模式（规格 5.3）；非工作态按 hotExtraction 处理。 */
export function modeOfStoppingState(state: number): WorkMode {
  if (state === PcmDeviceState.HOT_WATERING) {
    return WorkMode.HOT_WATER;
  }
  if (state === PcmDeviceState.COLD_EXTRACTIONING) {
    return WorkMode.EXTRACTION;
  }
  return WorkMode.HOT_EXTRACTION;
}

/** 完成态反推模式：真实设备只在回包里给完成态，计杯需要这层映射。 */
export function modeOfCompleteState(state: number): WorkMode {
  if (state === PcmDeviceState.HOT_WATER_COMPLETE) {
    return WorkMode.HOT_WATER;
  }
  if (state === PcmDeviceState.COLD_EXTRACTION_COMPLETE) {
    return WorkMode.EXTRACTION;
  }
  return WorkMode.HOT_EXTRACTION;
}

/** 设备列表页面阶段（规格 4.1 / 5.1 的页面级状态机）。 */
export enum DeviceListPhase {
  IDLE = 0,
  SCANNING = 1,
  FOUND = 2
}

/** 单次设备操作中状态，用于禁用重复点击与显示 Loading。 */
export enum PendingAction {
  NONE = 0,
  CONNECTING = 1,
  DISCONNECTING = 2
}

/** 连接过渡页阶段（规格 4.2：连接中 → 初始化中）。 */
export enum ConnectStage {
  IDLE = 0,
  CONNECTING = 1,
  INITIALIZING = 2
}

/** 连接失败原因（规格 6.3 的文案映射键）。 */
export enum ConnectFailure {
  NONE = 0,
  BLUETOOTH_OFF = 1,
  NOT_FOUND = 2,
  TIMEOUT = 3,
  DEVICE_DISCONNECTED = 4,
  SERVICES_UNAVAILABLE = 5,
  LINK_FAILED = 6,
  INIT_FAILED = 7,
  NOTIFY_FAILED = 8,
  CANCELED = 9,
  GENERIC = 10,
  /** 时间戳握手超时（DeviceConnectionFailure.timestampTimeout）。 */
  TIMESTAMP_TIMEOUT = 11,
  /** 本机不具备 BLE 能力（系统能力不可用）。 */
  NOT_SUPPORTED = 12,
  /** 蓝牙权限被拒绝。 */
  PERMISSION_DENIED = 13
}

/** 运行阶段（逆向逻辑：先加热到预设，再预浸泡 → 停顿 → 萃取）。 */
export enum RunPhase {
  NONE = 0,
  HEATING = 1,
  PRE_SOAK = 2,
  STANDSTILL = 3,
  EXTRACTION = 4
}
