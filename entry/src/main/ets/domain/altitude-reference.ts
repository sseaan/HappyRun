/** 海拔—参考上限温度表（按官方 App 的参考值整理）。 */
export class AltitudePoint {
  readonly altitudeM: number;
  readonly maxC: number;
  readonly maxF: number;

  constructor(altitudeM: number, maxC: number, maxF: number) {
    this.altitudeM = altitudeM;
    this.maxC = maxC;
    this.maxF = maxF;
  }
}

export function altitudeReference(): AltitudePoint[] {
  return [
    new AltitudePoint(0, 100, 212),
    new AltitudePoint(1640, 92, 198),
    new AltitudePoint(3281, 92, 198),
    new AltitudePoint(4921, 91, 196),
    new AltitudePoint(6561, 89, 192),
    new AltitudePoint(8202, 87, 189),
    new AltitudePoint(9842, 86, 187)
  ];
}
