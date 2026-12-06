import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN: number = 0x0B1E;
const TAG: string = 'HappyRunBle';

/**
 * 蓝牙诊断日志（唯一出口）。
 *
 * 真实 BLE 的行为只能靠真机确认，扫描/连接/写特征的关键状态与原始广播内容都走这里，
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
