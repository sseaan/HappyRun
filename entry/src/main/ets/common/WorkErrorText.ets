/**
 * 工作错误码 → 文案（A：PcmWorkErrorCode 1–5，文案取自 l10n 原文）。
 * 0 = normal，不显示。
 */
export function workErrorText(code: number): Resource | null {
  if (code === 1) {
    return $r('app.string.dryBurningTip');
  }
  if (code === 2) {
    return $r('app.string.batteryOverheatingTip');
  }
  if (code === 3) {
    return $r('app.string.heatingShortCircuitTip');
  }
  if (code === 4) {
    return $r('app.string.lowBatteryHotTip');
  }
  if (code === 5) {
    return $r('app.string.lowBatteryTip');
  }
  return null;
}
