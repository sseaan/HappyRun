import {
  PcmDeviceState, RunPhase, WorkMode, completeStateOfRunning, isCompleteState, isWorkingState,
  modeOfStoppingState
} from './device-state';

/** 本地命令的确认进度，与设备七态分别保存。 */
export enum RunCommand {
  NONE,
  STARTING,
  START_UNCONFIRMED,
  STOPPING,
  STOP_UNCONFIRMED
}

export function isStopping(command: number): boolean {
  return command === RunCommand.STOPPING || command === RunCommand.STOP_UNCONFIRMED;
}

export function isIdleSnapshot(state: number): boolean {
  return state === PcmDeviceState.STANDBY || isCompleteState(state);
}

export function validWorkMode(mode: number): boolean {
  return mode === WorkMode.HOT_EXTRACTION || mode === WorkMode.EXTRACTION || mode === WorkMode.HOT_WATER;
}

export function phaseOfRun(state: number, temperatureF: number, presetF: number): RunPhase {
  if (state === PcmDeviceState.COLD_EXTRACTIONING) {
    return RunPhase.EXTRACTION;
  }
  if (state === PcmDeviceState.HOT_WATERING) {
    return RunPhase.HEATING;
  }
  if (state === PcmDeviceState.HOT_EXTRACTIONING) {
    return temperatureF >= presetF - 0.5 ? RunPhase.EXTRACTION : RunPhase.HEATING;
  }
  return RunPhase.NONE;
}

/** 仅匹配同一段连续、无故障的运行和完成帧。停止后到达的工作帧不能重新开始计杯。 */
export class RunCompletion {
  private running: number = PcmDeviceState.STANDBY;
  private interrupted: boolean = false;

  interrupt(): void {
    this.interrupted = true;
  }

  observe(state: number, errorCode: number): number {
    if (errorCode !== 0) {
      this.interrupt();
    }
    if (isWorkingState(state)) {
      if (isWorkingState(this.running) && this.running !== state) {
        this.interrupt();
      }
      this.running = state;
      return -1;
    }
    const completed: boolean = !this.interrupted && isWorkingState(this.running) &&
      this.running !== PcmDeviceState.HOT_WATERING && completeStateOfRunning(this.running) === state;
    const mode: number = completed ? modeOfStoppingState(this.running) : -1;
    this.running = PcmDeviceState.STANDBY;
    this.interrupted = !isIdleSnapshot(state);
    return mode;
  }
}
