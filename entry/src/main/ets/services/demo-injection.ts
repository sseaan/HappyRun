/**
 * 演示场景注入（M2 先落服务层，M6 才做“演示测试”页面）。
 *
 * 规则：同一时刻只激活一个场景；页面不允许自己判断“是不是演示”，
 * 一律由 Mock 服务读取本开关。M6 的演示测试页只负责写入这里。
 */
export enum DemoScenario {
  NONE = 0,
  NO_DEVICE = 1,
  CONNECT_FAIL = 2,
  BLUETOOTH_OFF = 3,
  UNEXPECTED_DISCONNECT = 4,
  SAVE_FAIL = 5
}

export class DemoInjection {
  static readonly KEY_SCENARIO: string = 'demoScenario';

  static init(): void {
    if (AppStorage.get<number>(DemoInjection.KEY_SCENARIO) === undefined) {
      AppStorage.setOrCreate(DemoInjection.KEY_SCENARIO, DemoScenario.NONE);
    }
  }

  static current(): number {
    const value: number | undefined = AppStorage.get<number>(DemoInjection.KEY_SCENARIO);
    return value === undefined ? DemoScenario.NONE : value;
  }

  static is(scenario: DemoScenario): boolean {
    return DemoInjection.current() === scenario;
  }

  static set(scenario: number): void {
    AppStorage.setOrCreate(DemoInjection.KEY_SCENARIO, scenario);
  }

  static clear(): void {
    AppStorage.setOrCreate(DemoInjection.KEY_SCENARIO, DemoScenario.NONE);
  }
}
