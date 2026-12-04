import { WorkMode } from '../domain/device-state';

/** 工作模式 → 文案（截图与设置页共用）。 */
export function modeText(mode: number): Resource {
  if (mode === WorkMode.HOT_WATER) {
    return $r('app.string.onlyHeating');
  }
  if (mode === WorkMode.EXTRACTION) {
    return $r('app.string.onlyExtraction');
  }
  return $r('app.string.heatingExtraction');
}
