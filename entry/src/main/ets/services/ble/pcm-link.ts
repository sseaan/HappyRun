import { ConnectFailure } from '../../domain/device-state';
import { BleConstants, BleScanDevice, FragStatus, ProtocolMode } from './ble-constants';
import { BleTransport } from './ble-transport';
import { FrameFragmenter, FrameReassembler, PcmFrame, PcmFrameCodec } from './pcm-frame';
import {
  PcmCommands,
  PcmDeviceInfo,
  PcmDeviceSnapshot,
  PcmPacket,
  PcmTempSetting,
  PcmWorkParams,
  toBrewMode
} from './pcm-commands';

/**
 * 链路层日志：用 console 输出并带 `HappyRunBle` 前缀。
 * 这样协议层不依赖 HarmonyOS 的 hilog 模块，能在 node 下跑协议自测。
 */
function linkLog(message: string): void {
  console.info('HappyRunBle: ' + message);
}

/** 连接/初始化阶段（与 ConnectPage 的两段式进度对应）。 */
export enum LinkStage {
  IDLE = 0,
  SCANNING = 1,
  CONNECTING = 2,
  INITIALIZING = 3,
  READY = 4,
  FAILED = 5
}

/** 设备快照回调。 */
export type SnapshotListener = (snapshot: PcmDeviceSnapshot) => void;

/** 断连回调。 */
export type LinkLostListener = (reason: number) => void;

/** 一条等待回包的命令。 */
class PendingCommand {
  readonly packet: PcmPacket;
  readonly resolve: (ok: boolean) => void;
  timerId: number;
  attempts: number;

  constructor(packet: PcmPacket, resolve: (ok: boolean) => void) {
    this.packet = packet;
    this.resolve = resolve;
    this.timerId = -1;
    this.attempts = 0;
  }
}

/**
 * PCM 设备链路：连接 → 时间戳握手（协议回退）→ 读取配置 → 轮询状态。
 *
 * 时序依据（A/B）：PcmDevice.initConnect → initializeTimeProtocol（发时间包，
 * 成功即切到新协议/XOR，失败回退 legacy）→ getDeviceInfo / getTempSetting /
 * getDeviceWorkParam / getAppointment → readRealTimeData 轮询 getDeviceState。
 *
 * 命令重发 3 次、单次超时 4s（A）；帧分包按 MTU（B）。
 */
export class PcmLink {
  private readonly transport: BleTransport;
  private readonly reassembler: FrameReassembler = new FrameReassembler();
  private pending: Map<number, PendingCommand> = new Map<number, PendingCommand>();
  private stage: LinkStage = LinkStage.IDLE;
  private protocolMode: ProtocolMode = ProtocolMode.UNKNOWN;
  private rollingCode: number = BleConstants.ROLLING_CODE_MIN;
  private pollTimerId: number = -1;
  private snapshotListener: SnapshotListener | null = null;
  private lostListener: LinkLostListener | null = null;
  private lastSnapshot: PcmDeviceSnapshot | null = null;
  private connected: boolean = false;
  private fragmentCommand: number = -1;
  private fragmentPayload: number[] = [];

  constructor(transport: BleTransport) {
    this.transport = transport;
    this.transport.onNotification((bytes: number[]) => {
      this.handleBytes(bytes);
    });
    this.transport.onConnectionChange((connected: boolean, reason: number) => {
      this.handleConnectionChange(connected, reason);
    });
  }

  currentStage(): LinkStage {
    return this.stage;
  }

  isConnected(): boolean {
    return this.connected;
  }

  latestSnapshot(): PcmDeviceSnapshot | null {
    return this.lastSnapshot;
  }

  setSnapshotListener(listener: SnapshotListener): void {
    this.snapshotListener = listener;
  }

  setLinkLostListener(listener: LinkLostListener): void {
    this.lostListener = listener;
  }

  /** 扫描（透传传输层）。 */
  async scan(listener: (device: BleScanDevice) => void): Promise<boolean> {
    if (!this.transport.isAvailable()) {
      return false;
    }
    this.stage = LinkStage.SCANNING;
    return this.transport.startScan(listener);
  }

  stopScan(): void {
    this.transport.stopScan();
  }

  /**
   * 连接 + 初始化。失败时抛 ConnectFailure 对应的错误文案键（调用方映射）。
   */
  async connect(deviceId: string): Promise<void> {
    if (!this.transport.isAvailable()) {
      this.stage = LinkStage.FAILED;
      throw new Error(String(ConnectFailure.BLUETOOTH_OFF));
    }
    this.stage = LinkStage.CONNECTING;
    const failure: number = await this.transport.connect(deviceId);
    if (failure !== ConnectFailure.NONE) {
      this.stage = LinkStage.FAILED;
      // 传输层已区分“链路没连上 / 服务特征缺失 / 通知订阅失败”，直接透传。
      throw new Error(String(failure));
    }
    this.connected = true;
    this.reassembler.reset();
    this.stage = LinkStage.INITIALIZING;

    const handshake: boolean = await this.handshake();
    if (!handshake) {
      // 两代协议都收不到时间戳回应 → DeviceConnectionFailure.timestampTimeout。
      this.stage = LinkStage.FAILED;
      throw new Error(String(ConnectFailure.TIMESTAMP_TIMEOUT));
    }
    await this.readInitialConfig();
    this.stage = LinkStage.READY;
    this.startPolling();
  }

  async disconnect(): Promise<void> {
    this.stopPolling();
    this.clearPending();
    this.connected = false;
    this.stage = LinkStage.IDLE;
    this.protocolMode = ProtocolMode.UNKNOWN;
    this.lastSnapshot = null;
    await this.transport.disconnect();
  }

  // —— 命令 ——

  async requestState(): Promise<PcmDeviceSnapshot | null> {
    const ok: boolean = await this.send(PcmCommands.readDeviceState());
    if (!ok) {
      return null;
    }
    return this.lastSnapshot;
  }

  async requestTempSetting(): Promise<PcmTempSetting | null> {
    const ok: boolean = await this.send(PcmCommands.readTempSetting());
    return ok ? this.tempSetting : null;
  }

  tempSetting: PcmTempSetting | null = null;
  workParams: PcmWorkParams | null = null;
  deviceInfoValue: PcmDeviceInfo | null = null;

  deviceInfo(): PcmDeviceInfo | null {
    return this.deviceInfoValue;
  }

  async setTemperature(fahrenheit: number): Promise<boolean> {
    return this.send(PcmCommands.setTemperature(fahrenheit));
  }

  async setWorkParams(preSoakSeconds: number, standstillSeconds: number,
    extractionSeconds: number, flow: number): Promise<boolean> {
    const packets: PcmPacket[] = PcmCommands.setWorkParams(preSoakSeconds, standstillSeconds,
      extractionSeconds, flow);
    for (let index = 0; index < packets.length; index++) {
      const ok: boolean = await this.send(packets[index]);
      if (!ok) {
        return false;
      }
    }
    return true;
  }

  /**
   * 下发工作状态。入参是界面语义 WorkMode，这里显式转换成设备侧 BrewMode（预约模式字节不同，不能复用）。
   * 成功后按 APK 的顺序补读今日杯数与工作参数（A：setWorkState 后跟随 0x19 / 0x17）。
   */
  async setWorkState(workMode: number, running: boolean): Promise<boolean> {
    const ok: boolean = await this.send(PcmCommands.setWorkState(toBrewMode(workMode), running));
    if (ok) {
      await this.send(PcmCommands.readTodayCups());
      await this.send(PcmCommands.readWorkParams());
    }
    return ok;
  }

  /**
   * 恢复默认（A：`PcmDevice.reset()`）：`0x20`(6 字节 0) → `0x23` → `0x02` → `0x19` → `0x17`。
   * 任意一步失败即视为失败，与 APK 的“回读校验后提示”一致。
   */
  async resetDevice(): Promise<boolean> {
    const packets: PcmPacket[] = PcmCommands.reset();
    for (let index = 0; index < packets.length; index++) {
      const ok: boolean = await this.send(packets[index]);
      if (!ok) {
        return false;
      }
    }
    return true;
  }

  /** 读一次工作参数（保存后回读校验用）。 */
  async requestWorkParams(): Promise<PcmWorkParams | null> {
    const ok: boolean = await this.send(PcmCommands.readWorkParams());
    return ok ? this.workParams : null;
  }

  // —— 初始化与轮询 ——

  /**
   * 时间戳握手（A：失败即 timestampTimeout）。
   * 先试新协议 + XOR，再回退 legacy。
   */
  private async handshake(): Promise<boolean> {
    // 真机实测顺序：0x7F + 普通校验和（官方 App 行为）→ 0x7F + XOR 尾巴（旧固件）→ 0x7E legacy。
    this.protocolMode = ProtocolMode.TRYING_NEW;
    if (await this.send(PcmCommands.setTime(new Date()))) {
      linkLog('handshake ok: new protocol (0x7F, plain checksum)');
      return true;
    }
    this.protocolMode = ProtocolMode.XOR;
    if (await this.send(PcmCommands.setTime(new Date()))) {
      linkLog('handshake ok: new protocol + XOR suffix');
      return true;
    }
    this.protocolMode = ProtocolMode.LEGACY;
    if (await this.send(PcmCommands.setTime(new Date()))) {
      linkLog('handshake ok: legacy 0x7E');
      return true;
    }
    linkLog('handshake failed: no ack for 0x04 in any protocol mode');
    return false;
  }

  /** 初始读取：温度设置与工作参数（失败不中断连接）。 */
  private async readInitialConfig(): Promise<void> {
    await this.send(PcmCommands.readTempSetting());
    await this.send(PcmCommands.readWorkParams());
    await this.send(PcmCommands.readDeviceInfo());
    await this.send(PcmCommands.readTodayCups());
    await this.send(PcmCommands.readDeviceState());
  }

  private startPolling(): void {
    this.stopPolling();
    this.pollTimerId = setInterval(() => {
      this.requestState().catch(() => {
      });
    }, 1000);
  }

  private stopPolling(): void {
    if (this.pollTimerId === -1) {
      return;
    }
    clearInterval(this.pollTimerId);
    this.pollTimerId = -1;
  }

  // —— 收发 ——

  /** 只有显式 XOR 模式才追加 4 字节尾巴（真机实测：官方 App 默认不发尾巴）。 */
  private usesXor(): boolean {
    return this.protocolMode === ProtocolMode.XOR;
  }

  /** 发送魔数：新协议 0x7F，legacy 0x7E（真机实测：App 一律用 0x7F 发送，设备用 0x7E 回包）。 */
  private usesNewMagic(): boolean {
    return this.protocolMode !== ProtocolMode.LEGACY;
  }

  private buildFrame(packet: PcmPacket): number[] {
    let frame: number[] = PcmFrameCodec.build(packet.command, packet.payload, this.usesNewMagic());
    if (this.usesXor()) {
      const rolling: number = this.rollingCode;
      this.rollingCode = this.rollingCode >= BleConstants.ROLLING_CODE_MAX
        ? BleConstants.ROLLING_CODE_MIN
        : this.rollingCode + 1;
      frame = PcmFrameCodec.wrapRollingCode(frame, rolling,
        Math.floor(Math.random() * 256), Math.floor(Math.random() * 256));
    }
    return frame;
  }

  /** 发送一条命令并等待回包（重发 3 次、单次超时 4s）。 */
  private send(packet: PcmPacket): Promise<boolean> {
    return new Promise<boolean>((resolve: (ok: boolean) => void) => {
      if (!this.connected && this.stage !== LinkStage.INITIALIZING) {
        resolve(false);
        return;
      }
      const existing: PendingCommand | undefined = this.pending.get(packet.command);
      if (existing !== undefined) {
        // 同命令在途：直接复用结果，避免回包串号。
        resolve(false);
        return;
      }
      const entry: PendingCommand = new PendingCommand(packet, resolve);
      this.pending.set(packet.command, entry);
      this.transmit(entry);
    });
  }

  private transmit(entry: PendingCommand): void {
    entry.attempts += 1;
    const frame: number[] = this.buildFrame(entry.packet);
    const chunks: number[][] = FrameFragmenter.split(frame, this.transport.payloadSize());
    let chain: Promise<boolean> = Promise.resolve(true);
    for (let index = 0; index < chunks.length; index++) {
      const chunk: number[] = chunks[index];
      chain = chain.then((ok: boolean) => {
        if (!ok) {
          return false;
        }
        return this.transport.write(chunk);
      });
    }
    chain.then((ok: boolean) => {
      if (!ok) {
        this.finish(entry, false);
        return;
      }
      entry.timerId = setTimeout(() => {
        if (entry.attempts < BleConstants.RESEND_TIMES) {
          this.transmit(entry);
          return;
        }
        this.finish(entry, false);
      }, BleConstants.COMMAND_TIMEOUT_MS);
    }).catch(() => {
      this.finish(entry, false);
    });
  }

  private finish(entry: PendingCommand, ok: boolean): void {
    if (entry.timerId !== -1) {
      clearTimeout(entry.timerId);
      entry.timerId = -1;
    }
    const current: PendingCommand | undefined = this.pending.get(entry.packet.command);
    if (current !== undefined && current !== entry) {
      return;
    }
    this.pending.delete(entry.packet.command);
    entry.resolve(ok);
  }

  private clearPending(): void {
    const entries: Array<PendingCommand> = Array.from(this.pending.values());
    this.pending.clear();
    for (let index = 0; index < entries.length; index++) {
      const entry: PendingCommand = entries[index];
      if (entry.timerId !== -1) {
        clearTimeout(entry.timerId);
      }
      entry.resolve(false);
    }
  }

  private handleBytes(bytes: number[]): void {
    this.reassembler.push(bytes);
    let frame: number[] = this.reassembler.next();
    while (frame.length > 0) {
      this.handleFrame(frame);
      frame = this.reassembler.next();
    }
  }

  private handleFrame(frame: number[]): void {
    let parsed: PcmFrame | null = PcmFrameCodec.parse(frame);
    if (parsed === null && this.usesXor()) {
      const unwrapped = PcmFrameCodec.unwrapRollingCode(frame);
      if (unwrapped !== null) {
        parsed = PcmFrameCodec.parse(unwrapped.frame);
      }
    }
    if (parsed === null) {
      return;
    }
    // 长度高字节高 2 位是分片状态：0x40 首片、0x80 中间片、0xC0 末片（真机实测）。
    const fragment: number = (parsed.raw[1] >> 6) & 0x03;
    if (fragment === FragStatus.FIRST_PACK) {
      this.fragmentCommand = parsed.command;
      this.fragmentPayload = parsed.payload.slice(0);
      return;
    }
    if (fragment === FragStatus.FRAGING) {
      if (this.fragmentCommand === parsed.command) {
        this.fragmentPayload = this.fragmentPayload.concat(parsed.payload);
      }
      return;
    }
    if (fragment === FragStatus.LAST_PACK) {
      if (this.fragmentCommand === parsed.command) {
        const merged: number[] = this.fragmentPayload.concat(parsed.payload);
        this.fragmentCommand = -1;
        this.fragmentPayload = [];
        this.dispatch(new PcmFrame(parsed.command, merged, parsed.raw));
        return;
      }
      this.dispatch(parsed);
      return;
    }
    this.dispatch(parsed);
  }

  private dispatch(frame: PcmFrame): void {
    if (frame.command === 0x00) {
      const snapshot: PcmDeviceSnapshot | null = PcmCommands.parseDeviceState(frame.payload);
      if (snapshot !== null) {
        this.lastSnapshot = snapshot;
        const listener: SnapshotListener | null = this.snapshotListener;
        if (listener !== null) {
          listener(snapshot);
        }
      }
    } else if (frame.command === 0x15) {
      const setting: PcmTempSetting | null = PcmCommands.parseTempSetting(frame.payload);
      if (setting !== null) {
        this.tempSetting = setting;
      }
    } else if (frame.command === 0x18) {
      const params: PcmWorkParams | null = PcmCommands.parseWorkParams(frame.payload);
      if (params !== null) {
        this.workParams = params;
      }
    } else if (frame.command === 0x08) {
      const info: PcmDeviceInfo | null = PcmCommands.parseDeviceInfo(frame.payload);
      if (info !== null) {
        this.deviceInfoValue = info;
      }
    }
    const entry: PendingCommand | undefined = this.pending.get(frame.command);
    if (entry !== undefined) {
      this.finish(entry, true);
    }
  }

  private handleConnectionChange(connected: boolean, reason: number): void {
    if (connected) {
      return;
    }
    const wasConnected: boolean = this.connected;
    this.connected = false;
    this.stopPolling();
    this.clearPending();
    if (wasConnected) {
      this.stage = LinkStage.FAILED;
      const listener: LinkLostListener | null = this.lostListener;
      if (listener !== null) {
        listener(reason);
      }
    }
  }
}
