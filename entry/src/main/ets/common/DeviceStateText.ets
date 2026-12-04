import { PcmDeviceState, isCompleteState } from '../domain/device-state';

export { isCompleteState };

/** 设备状态 → 中文文案（规格 2.2 / 7.3）。 */
export function deviceStateText(state: number): Resource {
  if (state === PcmDeviceState.HOT_EXTRACTIONING) {
    return $r('app.string.heatingExtractioning');
  }
  if (state === PcmDeviceState.HOT_EXTRACTION_COMPLETE) {
    return $r('app.string.heatingExtractionComplete');
  }
  if (state === PcmDeviceState.COLD_EXTRACTIONING) {
    return $r('app.string.onlyExtractioning');
  }
  if (state === PcmDeviceState.COLD_EXTRACTION_COMPLETE) {
    return $r('app.string.onlyExtractionComplete');
  }
  if (state === PcmDeviceState.HOT_WATERING) {
    return $r('app.string.heating');
  }
  if (state === PcmDeviceState.HOT_WATER_COMPLETE) {
    return $r('app.string.heatComplete');
  }
  return $r('app.string.standby');
}

