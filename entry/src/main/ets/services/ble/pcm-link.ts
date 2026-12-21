import { ConnectFailure } from '../../domain/device-state';
import { BleConstants, BleScanDevice, FragStatus, ProtocolMode } from './ble-constants';
import { BleTransport } from './ble-transport';
import { FrameFragmenter, FrameReassembler, PcmFrame, PcmFrameCodec } from './pcm-frame';
import {
  PcmCommandId,
  PcmCommands,
  PcmDeviceInfo,
  PcmDeviceSnapshot,
  PcmPacket,
  PcmTempSetting,
  PcmWorkParams,
  toBrewMode
} from './pcm-commands';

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

export type SnapshotListener = (snapshot: PcmDeviceSnapshot) => void;
export type LinkLostListener = (reason: number) => void;
type CommandResult = PcmDeviceSnapshot | PcmTempSetting | PcmWorkParams | PcmDeviceInfo | null;
const WRITE_TIMEOUT_MS: number = 1000;

/** 单条命令仅在当前会话、当前 pending 项中有效。 */
class PendingCommand {
  readonly packet: PcmPacket;
  readonly generation: number;
  readonly resolvers: Array<(ok: boolean) => void> = [];
  timerId: number = -1;
  attempts: number = 0;
  writeStarted: boolean = false;
  completed: boolean = false;
  result: CommandResult = null;

  constructor(packet: PcmPacket, generation: number, resolve: (ok: boolean) => void) {
    this.packet = packet;
    this.generation = generation;
    this.resolvers.push(resolve);
  }
}

class WriteJob {
  readonly entry: PendingCommand;
  readonly chunks: number[][];

  constructor(entry: PendingCommand, chunks: number[][]) {
    this.entry = entry;
    this.chunks = chunks;
  }
}

/** PCM 链路：连接会话、命令确认、分片写入与快照均由当前 generation 隔离。 */
export class PcmLink {
  private readonly transport: BleTransport;
  private readonly reassembler: FrameReassembler = new FrameReassembler();
  private pending: Map<number, PendingCommand> = new Map<number, PendingCommand>();
  private writeQueue: WriteJob[] = [];
  private writingSession: number = -1;
  private generation: number = 0;
  private stage: LinkStage = LinkStage.IDLE;
  private protocolMode: ProtocolMode = ProtocolMode.UNKNOWN;
  private rollingCode: number = BleConstants.ROLLING_CODE_MIN;
  private pollTimerId: number = -1;
  private snapshotListener: SnapshotListener | null = null;
  private lostListener: LinkLostListener | null = null;
  private lastSnapshot: PcmDeviceSnapshot | null = null;
  private lastStateAt: number = 0;
  private lastStateGeneration: number = -1;
  private stateFailures: number = 0;
  private connected: boolean = false;
  private fragmentCommand: number = -1;
  private fragmentPayload: number[] = [];
  private scanSequence: number = 0;
  private scanRestoreStage: LinkStage | null = null;

  constructor(transport: BleTransport) {
    this.transport = transport;
  }

  currentStage(): LinkStage { return this.stage; }
  isConnected(): boolean { return this.connected; }

  /** 当前链路代次。换机、断开或连接失效时递增。 */
  sessionId(): number { return this.generation; }

  /** 最近 5 秒内收到当前会话有效状态，且链路已完成初始化。 */
  hasFreshState(): boolean {
    const elapsed: number = Date.now() - this.lastStateAt;
    return this.connected && this.stage === LinkStage.READY && this.lastStateGeneration === this.generation &&
      this.lastStateAt > 0 && elapsed >= 0 && elapsed <= 5000;
  }

  latestSnapshot(): PcmDeviceSnapshot | null { return this.lastSnapshot; }
  setSnapshotListener(listener: SnapshotListener): void { this.snapshotListener = listener; }
  setLinkLostListener(listener: LinkLostListener): void { this.lostListener = listener; }

  async scan(listener: (device: BleScanDevice) => void): Promise<boolean> {
    if (!this.transport.isAvailable()) return false;
    const sequence: number = ++this.scanSequence;
    if (this.stage === LinkStage.IDLE || this.stage === LinkStage.FAILED) {
      this.scanRestoreStage = this.stage;
      this.stage = LinkStage.SCANNING;
    } else if (this.stage === LinkStage.SCANNING && this.scanRestoreStage === null) {
      this.scanRestoreStage = LinkStage.IDLE;
    }
    let started: boolean = false;
    try {
      started = await this.transport.startScan(listener);
    } catch (error) {
      if (sequence === this.scanSequence) this.restoreScanStage();
      throw error;
    }
    if (sequence !== this.scanSequence) return false;
    if (!started) {
      this.restoreScanStage();
      this.stopTransportScan();
      return false;
    }
    return true;
  }

  stopScan(): void {
    this.scanSequence += 1;
    this.restoreScanStage();
    this.stopTransportScan();
  }

  private restoreScanStage(): void {
    const restore: LinkStage | null = this.scanRestoreStage;
    this.scanRestoreStage = null;
    if (restore !== null && this.stage === LinkStage.SCANNING) this.stage = restore;
  }

  private stopTransportScan(): void {
    try {
      this.transport.stopScan();
    } catch (error) {
      // 传输层未开始或已经清理时忽略停止失败。
    }
  }

  async connect(deviceId: string): Promise<void> {
    const session: number = this.beginSession(LinkStage.CONNECTING);
    this.transport.onNotification((bytes: number[]) => {
      if (this.isSession(session)) this.handleBytes(bytes);
    });
    this.transport.onConnectionChange((connected: boolean, reason: number) => {
      if (this.isSession(session)) this.handleConnectionChange(connected, reason);
    });
    if (!this.transport.isAvailable()) {
      this.failConnect(session, ConnectFailure.BLUETOOTH_OFF);
    }
    let failure: number;
    try {
      failure = await this.transport.connect(deviceId);
    } catch (error) {
      this.failConnect(session, ConnectFailure.LINK_FAILED);
      return;
    }
    if (!this.isSession(session)) throw new Error(String(ConnectFailure.DEVICE_DISCONNECTED));
    if (failure !== ConnectFailure.NONE) this.failConnect(session, failure);

    this.connected = true;
    this.stage = LinkStage.INITIALIZING;
    const handshake: boolean = await this.handshake(session);
    if (!this.isSession(session)) throw new Error(String(ConnectFailure.DEVICE_DISCONNECTED));
    if (!handshake) this.failConnect(session, ConnectFailure.TIMESTAMP_TIMEOUT);

    // 配置回读尽力完成，不阻塞 READY；当前会话必须取得有效状态才算初始化成功。
    await this.send(PcmCommands.readTempSetting());
    if (!this.isSession(session)) throw new Error(String(ConnectFailure.DEVICE_DISCONNECTED));
    await this.send(PcmCommands.readWorkParams());
    if (!this.isSession(session)) throw new Error(String(ConnectFailure.DEVICE_DISCONNECTED));
    await this.send(PcmCommands.readDeviceInfo());
    if (!this.isSession(session)) throw new Error(String(ConnectFailure.DEVICE_DISCONNECTED));
    await this.send(PcmCommands.readTodayCups());
    if (!this.isSession(session)) throw new Error(String(ConnectFailure.DEVICE_DISCONNECTED));
    const stateOk: boolean = await this.send(PcmCommands.readDeviceState());
    if (!this.isSession(session)) throw new Error(String(ConnectFailure.DEVICE_DISCONNECTED));
    if (!stateOk || this.lastStateGeneration !== session) this.failConnect(session, ConnectFailure.INIT_FAILED);

    this.stateFailures = 0;
    this.stage = LinkStage.READY;
    this.startPolling(session);
  }

  async disconnect(): Promise<void> {
    this.beginSession(LinkStage.IDLE);
    this.clearSessionData();
    await this.transport.disconnect();
  }

  async requestState(): Promise<PcmDeviceSnapshot | null> {
    if (this.pending.has(PcmCommandId.DEVICE_STATE)) return null;
    const session: number = this.generation;
    const entry: PendingCommand | null = await this.sendEntry(PcmCommands.readDeviceState());
    if (entry !== null && entry.result !== null) return entry.result as PcmDeviceSnapshot;
    if (this.isSession(session) && this.stage === LinkStage.READY) {
      this.stateFailures += 1;
      if (this.stateFailures >= 3) this.failStateSession(session);
    }
    return null;
  }

  async requestTempSetting(): Promise<PcmTempSetting | null> {
    return await this.requestParsed<PcmTempSetting>(PcmCommands.readTempSetting());
  }

  tempSetting: PcmTempSetting | null = null;
  workParams: PcmWorkParams | null = null;
  deviceInfoValue: PcmDeviceInfo | null = null;

  deviceInfo(): PcmDeviceInfo | null { return this.deviceInfoValue; }

  async setTemperature(fahrenheit: number): Promise<boolean> {
    let packet: PcmPacket | null = null;
    try {
      packet = PcmCommands.setTemperature(fahrenheit);
    } catch (error) {
      return false;
    }
    if (packet === null) return false;
    return this.send(packet);
  }

  async setWorkParams(preSoakSeconds: number, standstillSeconds: number,
    extractionSeconds: number, flow: number): Promise<boolean> {
    const packets: PcmPacket[] = PcmCommands.setWorkParams(preSoakSeconds, standstillSeconds,
      extractionSeconds, flow);
    if (packets.length === 0) return false;
    for (let index = 0; index < packets.length; index++) {
      if (!await this.send(packets[index])) return false;
    }
    return true;
  }

  /** ACK 仅确认设备收到命令；运行/待机状态必须由新的状态快照确认。 */
  async setWorkState(workMode: number, running: boolean): Promise<boolean> {
    return this.send(PcmCommands.setWorkState(toBrewMode(workMode), running));
  }

  async resetDevice(): Promise<boolean> {
    const session: number = this.generation;
    const packets: PcmPacket[] = PcmCommands.reset();
    for (let index = 0; index < packets.length; index++) {
      if (!this.isSession(session)) return false;
      if (!await this.send(packets[index])) return false;
      if (!this.isSession(session)) return false;
    }
    return true;
  }

  async requestWorkParams(): Promise<PcmWorkParams | null> {
    return await this.requestParsed<PcmWorkParams>(PcmCommands.readWorkParams());
  }

  private async requestParsed<T extends CommandResult>(packet: PcmPacket): Promise<T | null> {
    const entry: PendingCommand | null = await this.sendEntry(packet);
    if (entry === null || !entry.completed || entry.result === null) return null;
    return entry.result as T;
  }

  private beginSession(stage: LinkStage): number {
    this.generation += 1;
    this.scanSequence += 1;
    this.scanRestoreStage = null;
    this.stopPolling();
    this.clearPending();
    this.writeQueue = [];
    this.writingSession = -1;
    this.reassembler.reset();
    this.fragmentCommand = -1;
    this.fragmentPayload = [];
    this.connected = false;
    this.stage = stage;
    this.protocolMode = ProtocolMode.UNKNOWN;
    this.rollingCode = BleConstants.ROLLING_CODE_MIN;
    this.clearSessionData();
    return this.generation;
  }

  private clearSessionData(): void {
    this.lastSnapshot = null;
    this.lastStateAt = 0;
    this.lastStateGeneration = -1;
    this.stateFailures = 0;
    this.tempSetting = null;
    this.workParams = null;
    this.deviceInfoValue = null;
  }

  private isSession(session: number): boolean { return session === this.generation; }

  private failConnect(session: number, failure: number): never {
    if (this.isSession(session)) {
      this.beginSession(LinkStage.FAILED);
      // beginSession advances the generation, invalidating every continuation from this attempt.
      void this.transport.disconnect();
    }
    throw new Error(String(failure));
  }

  private async handshake(session: number): Promise<boolean> {
    this.protocolMode = ProtocolMode.TRYING_NEW;
    if (await this.send(PcmCommands.setTime(new Date())) && this.isSession(session)) {
      linkLog('handshake ok: new protocol (0x7F)');
      return true;
    }
    if (!this.isSession(session)) return false;
    this.protocolMode = ProtocolMode.XOR;
    if (await this.send(PcmCommands.setTime(new Date())) && this.isSession(session)) {
      linkLog('handshake ok: new protocol + XOR suffix');
      return true;
    }
    if (!this.isSession(session)) return false;
    this.protocolMode = ProtocolMode.LEGACY;
    if (await this.send(PcmCommands.setTime(new Date())) && this.isSession(session)) {
      linkLog('handshake ok: legacy 0x7E');
      return true;
    }
    linkLog('handshake failed: no valid response for 0x04');
    return false;
  }

  private startPolling(session: number): void {
    this.stopPolling();
    this.pollTimerId = setInterval(() => {
      if (this.isSession(session) && this.stage === LinkStage.READY &&
        !this.pending.has(PcmCommandId.DEVICE_STATE)) {
        this.requestState().catch(() => {});
      }
    }, 1000);
  }

  private stopPolling(): void {
    if (this.pollTimerId === -1) return;
    clearInterval(this.pollTimerId);
    this.pollTimerId = -1;
  }

  private usesXor(): boolean { return this.protocolMode === ProtocolMode.XOR; }
  private usesNewMagic(): boolean { return this.protocolMode !== ProtocolMode.LEGACY; }

  private buildFrame(packet: PcmPacket): number[] {
    let frame: number[] = PcmFrameCodec.build(packet.command, packet.payload, this.usesNewMagic());
    if (this.usesXor()) {
      const rolling: number = this.rollingCode;
      this.rollingCode = this.rollingCode >= BleConstants.ROLLING_CODE_MAX
        ? BleConstants.ROLLING_CODE_MIN : this.rollingCode + 1;
      frame = PcmFrameCodec.wrapRollingCode(frame, rolling,
        Math.floor(Math.random() * 256), Math.floor(Math.random() * 256));
    }
    return frame;
  }

  private send(packet: PcmPacket): Promise<boolean> {
    return this.sendEntry(packet).then((entry: PendingCommand | null) => entry !== null && entry.completed);
  }

  private async sendEntry(packet: PcmPacket): Promise<PendingCommand | null> {
    if (!this.connected && this.stage !== LinkStage.INITIALIZING) return null;

    const existing: PendingCommand | undefined = this.pending.get(packet.command);
    const isStop: boolean = packet.command === PcmCommandId.SET_WORK_STATE &&
      packet.payload.length > 1 && packet.payload[1] === 0;
    if (isStop && existing !== undefined) {
      const existingIsStop: boolean = existing.packet.payload.length > 1 && existing.packet.payload[1] === 0;
      if (existingIsStop) {
        return new Promise<PendingCommand | null>((resolve: (entry: PendingCommand | null) => void) => {
          existing.resolvers.push((ok: boolean) => resolve(ok ? existing : null));
        });
      }
      this.finish(existing, false);
    } else if (existing !== undefined) {
      return null;
    }

    return new Promise<PendingCommand | null>((resolve: (entry: PendingCommand | null) => void) => {
      const session: number = this.generation;
      const entry: PendingCommand = new PendingCommand(packet, session, (ok: boolean) => resolve(ok ? entry : null));
      this.pending.set(packet.command, entry);
      this.transmit(entry, isStop);
    });
  }

  private transmit(entry: PendingCommand, priority: boolean = false): void {
    if (!this.isCurrent(entry)) return;
    entry.attempts += 1;
    let chunks: number[][];
    try {
      chunks = FrameFragmenter.split(this.buildFrame(entry.packet), this.transport.payloadSize());
    } catch (error) {
      this.finish(entry, false);
      return;
    }
    const job: WriteJob = new WriteJob(entry, chunks);
    if (priority) this.writeQueue.unshift(job);
    else this.writeQueue.push(job);
    this.drainWrites();
  }

  private drainWrites(): void {
    if (this.writingSession === this.generation) return;
    const job: WriteJob | undefined = this.writeQueue.shift();
    if (job === undefined) return;
    this.writingSession = job.entry.generation;
    this.writeFrame(job).then(() => {
      if (this.writingSession !== job.entry.generation) return;
      this.writingSession = -1;
      this.drainWrites();
    });
  }

  private async writeFrame(job: WriteJob): Promise<void> {
    const entry: PendingCommand = job.entry;
    for (let index = 0; index < job.chunks.length; index++) {
      if (!this.isCurrent(entry)) return;
      entry.writeStarted = true;
      let ok: boolean = false;
      try {
        ok = await this.writeWithTimeout(job.chunks[index]);
      } catch (error) {
        ok = false;
      }
      if (!this.isCurrent(entry)) return;
      if (!ok) {
        this.finish(entry, false);
        return;
      }
    }
    // 通知可先于 write Promise 完成：完成后仅确认 pending 仍有效，绝不重新挂重试计时器。
    if (!this.isCurrent(entry)) return;
    entry.timerId = setTimeout(() => {
      if (!this.isCurrent(entry)) return;
      const noRetry: boolean = entry.packet.command === PcmCommandId.SET_WORK_STATE;
      if (!noRetry && entry.attempts < BleConstants.RESEND_TIMES) this.transmit(entry);
      else this.finish(entry, false);
    }, BleConstants.COMMAND_TIMEOUT_MS);
  }

  private writeWithTimeout(bytes: number[]): Promise<boolean> {
    return new Promise<boolean>((resolve: (ok: boolean) => void) => {
      let settled: boolean = false;
      const timer: number = setTimeout(() => {
        if (!settled) {
          settled = true;
          resolve(false);
        }
      }, WRITE_TIMEOUT_MS);
      this.transport.write(bytes).then((ok: boolean) => {
        if (!settled) {
          settled = true;
          clearTimeout(timer);
          resolve(ok);
        }
      }).catch(() => {
        if (!settled) {
          settled = true;
          clearTimeout(timer);
          resolve(false);
        }
      });
    });
  }

  private failStateSession(session: number): void {
    if (!this.isSession(session)) return;
    this.beginSession(LinkStage.FAILED);
    void this.transport.disconnect();
    const listener: LinkLostListener | null = this.lostListener;
    if (listener !== null) listener(ConnectFailure.INIT_FAILED);
  }

  private isCurrent(entry: PendingCommand): boolean {
    return this.isSession(entry.generation) && !entry.completed && this.pending.get(entry.packet.command) === entry;
  }

  private finish(entry: PendingCommand, ok: boolean): void {
    if (entry.completed) return;
    if (entry.timerId !== -1) {
      clearTimeout(entry.timerId);
      entry.timerId = -1;
    }
    if (this.pending.get(entry.packet.command) === entry) this.pending.delete(entry.packet.command);
    entry.completed = true;
    const resolvers: Array<(ok: boolean) => void> = entry.resolvers.splice(0);
    for (let index = 0; index < resolvers.length; index++) resolvers[index](ok);
  }

  private clearPending(): void {
    const entries: Array<PendingCommand> = Array.from(this.pending.values());
    this.pending.clear();
    for (let index = 0; index < entries.length; index++) this.finish(entries[index], false);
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
      if (unwrapped !== null) parsed = PcmFrameCodec.parse(unwrapped.frame);
    }
    if (parsed === null) return;
    const fragment: number = (parsed.raw[1] >> 6) & 0x03;
    if (fragment === FragStatus.FIRST_PACK) {
      this.fragmentCommand = parsed.command;
      this.fragmentPayload = parsed.payload.slice(0);
      return;
    }
    if (fragment === FragStatus.FRAGING) {
      if (this.fragmentCommand === parsed.command) this.fragmentPayload = this.fragmentPayload.concat(parsed.payload);
      return;
    }
    if (fragment === FragStatus.LAST_PACK) {
      if (this.fragmentCommand === parsed.command) {
        const merged: number[] = this.fragmentPayload.concat(parsed.payload);
        this.fragmentCommand = -1;
        this.fragmentPayload = [];
        this.dispatch(new PcmFrame(parsed.command, merged, parsed.raw));
      } else this.dispatch(parsed);
      return;
    }
    this.dispatch(parsed);
  }

  private dispatch(frame: PcmFrame): void {
    const entry: PendingCommand | undefined = this.pending.get(frame.command);
    if (frame.command === PcmCommandId.DEVICE_STATE) {
      const snapshot: PcmDeviceSnapshot | null = PcmCommands.parseDeviceState(frame.payload);
      if (snapshot !== null) {
        this.lastSnapshot = snapshot;
        this.lastStateAt = Date.now();
        this.lastStateGeneration = this.generation;
        this.stateFailures = 0;
        if (entry !== undefined && entry.writeStarted) {
          entry.result = snapshot;
          this.finish(entry, true);
        }
        if (this.connected) {
          const listener: SnapshotListener | null = this.snapshotListener;
          if (listener !== null) listener(snapshot);
        }
      } else if (entry !== undefined && entry.writeStarted) this.finish(entry, false);
      return;
    }

    if (frame.command === PcmCommandId.GET_TEMP_SETTING) {
      const setting: PcmTempSetting | null = PcmCommands.parseTempSetting(frame.payload);
      if (setting === null) {
        if (entry !== undefined && entry.writeStarted) this.finish(entry, false);
        return;
      }
      this.tempSetting = setting;
      this.completeParsed(entry, setting);
      return;
    }
    if (frame.command === PcmCommandId.GET_WORK_PARAM) {
      const params: PcmWorkParams | null = PcmCommands.parseWorkParams(frame.payload);
      if (params === null) {
        if (entry !== undefined && entry.writeStarted) this.finish(entry, false);
        return;
      }
      this.workParams = params;
      this.completeParsed(entry, params);
      return;
    }
    if (frame.command === PcmCommandId.GET_DEVICE_INFO) {
      const info: PcmDeviceInfo | null = PcmCommands.parseDeviceInfo(frame.payload);
      if (info === null) {
        if (entry !== undefined && entry.writeStarted) this.finish(entry, false);
        return;
      }
      this.deviceInfoValue = info;
      this.completeParsed(entry, info);
      return;
    }

    if (entry === undefined || !entry.writeStarted) return;
    if (frame.command === PcmCommandId.SET_TEMP_SETTING) {
      const echoed: number = entry.packet.payload[0];
      if (frame.payload.length !== 1 || frame.payload[0] !== echoed) {
        this.finish(entry, false);
        return;
      }
    } else if (frame.command === PcmCommandId.SET_WORK_STATE || frame.command === PcmCommandId.SET_TIME ||
      frame.command === PcmCommandId.SET_WORK_PARAM) {
      if (frame.payload.length !== 1 || frame.payload[0] !== 1) {
        this.finish(entry, false);
        return;
      }
    }
    this.finish(entry, true);
  }

  private completeParsed(entry: PendingCommand | undefined, value: CommandResult): void {
    if (entry === undefined || !entry.writeStarted) return;
    entry.result = value;
    this.finish(entry, true);
  }

  private handleConnectionChange(connected: boolean, reason: number): void {
    if (connected) return;
    if (this.stage === LinkStage.CONNECTING || this.stage === LinkStage.INITIALIZING) {
      this.beginSession(LinkStage.FAILED);
      return;
    }
    if (!this.connected) return;
    this.beginSession(LinkStage.FAILED);
    const listener: LinkLostListener | null = this.lostListener;
    if (listener !== null) listener(reason);
  }
}
