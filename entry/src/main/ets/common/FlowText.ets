import { FLOW_LEVEL_HIGH, FLOW_LEVEL_LOW, flowLevel } from '../domain/device-params';

/** 流速档位 → 文案（低 / 中 / 高，逆向得到的设置页展示方式）。 */
export function flowLevelText(flow: number): Resource {
  const level: number = flowLevel(flow);
  if (level === FLOW_LEVEL_LOW) {
    return $r('app.string.flowLow');
  }
  if (level === FLOW_LEVEL_HIGH) {
    return $r('app.string.flowHigh');
  }
  return $r('app.string.flowMedium');
}
