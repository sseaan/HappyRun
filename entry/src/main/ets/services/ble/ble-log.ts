import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN: number = 0x0B1E;
const TAG: string = 'HappyRunBle';

/**
 * 蓝牙诊断日志（唯一出口）。
 *
 * 只允许写入固定事件、计数与受限数值错误码；
 * 不得写入设备标识/名称、广播内容、UUID 明细、收发报文或异常文本。
 * 抓日志：`hdc shell hilog | grep HappyRunBle`。
 */
export class BleLog {
  static info(message: string): void {
    hilog.info(DOMAIN, TAG, '%{public}s', message);
  }

  static warn(message: string): void {
    hilog.warn(DOMAIN, TAG, '%{public}s', message);
  }
}
