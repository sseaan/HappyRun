import { AppTheme } from './AppTheme';
import { fahrenheitToCelsius } from '../domain/device-params';

/** 温度分段阈值（按摄氏度显示值判断，仅影响颜色）。 */
export const TEMP_MID_C: number = 60;
export const TEMP_HIGH_C: number = 85;

/**
 * 当前温度 → 圆环/数值颜色（绿 <60℃、黄 60–85℃、红 ≥85℃）。
 * 只做视觉提示，不参与任何控制逻辑。
 */
export function temperatureColorC(celsius: number): string {
  if (celsius >= TEMP_HIGH_C) {
    return AppTheme.TEMP_HIGH;
  }
  if (celsius >= TEMP_MID_C) {
    return AppTheme.TEMP_MID;
  }
  return AppTheme.TEMP_LOW;
}

export function temperatureColorF(fahrenheit: number): string {
  return temperatureColorC(fahrenheitToCelsius(fahrenheit));
}
