/** 倒计时文本：两位补零的 mm:ss（规格 4.3）。 */
export function formatMmSs(totalSeconds: number): string {
  const safe: number = Math.max(0, Math.floor(totalSeconds));
  const minutes: number = Math.floor(safe / 60);
  const seconds: number = safe % 60;
  const mm: string = minutes < 10 ? `0${minutes}` : `${minutes}`;
  const ss: string = seconds < 10 ? `0${seconds}` : `${seconds}`;
  return `${mm}:${ss}`;
}
