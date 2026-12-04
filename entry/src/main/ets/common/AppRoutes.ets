/**
 * Route names + navigation helpers.
 *
 * The app has one Activity-level page (`pages/Index`) whose HdsNavigation owns a
 * NavPathStack; every other screen is a NavDestination matched by `routeMap`.
 * Keeping route names here means no page hard-codes a path string.
 */
export class AppRoutes {
  static readonly DEVICE_LIST: string = 'device-list';
  static readonly CONNECT: string = 'connect';
  /** 控制页发起的重连：同一个过渡页，只是失败时的返回目标不同。 */
  static readonly RECONNECT: string = 'reconnect';
  static readonly SETTING: string = 'setting';
  static readonly DEMO_TESTS: string = 'demo-tests';
  static readonly CUP_STATS: string = 'cup-stats';
  static readonly DEVICE_SEARCH: string = 'device-search';
  static readonly MORE_SETTINGS: string = 'more-settings';
  static readonly APPOINTMENT: string = 'appointment';
}

/** One navigation target shown by the temporary M0 scaffold panel. */
export class RouteTarget {
  readonly route: string;
  readonly title: Resource;

  constructor(route: string, title: Resource) {
    this.route = route;
    this.title = title;
  }
}

export function routeTargets(): RouteTarget[] {
  return [
    new RouteTarget(AppRoutes.DEVICE_LIST, $r('app.string.deviceListTitle')),
    new RouteTarget(AppRoutes.CONNECT, $r('app.string.connectPageTitle')),
    new RouteTarget(AppRoutes.SETTING, $r('app.string.personSetting')),
    new RouteTarget(AppRoutes.DEMO_TESTS, $r('app.string.demoTestsTitle'))
  ];
}

export function secondaryRouteTargets(): RouteTarget[] {
  return [
    new RouteTarget(AppRoutes.CONNECT, $r('app.string.connectPageTitle')),
    new RouteTarget(AppRoutes.SETTING, $r('app.string.personSetting')),
    new RouteTarget(AppRoutes.DEMO_TESTS, $r('app.string.demoTestsTitle'))
  ];
}

/**
 * Tiny façade over NavPathStack.
 *
 * Pages never hold their own stack: they call `AppNav.push(route)`, so a flow can
 * be re-wired later without touching each page.
 */
export class AppNav {
  private static stack: NavPathStack | null = null;

  static attach(stack: NavPathStack): void {
    AppNav.stack = stack;
  }

  static isAttached(): boolean {
    return AppNav.stack !== null;
  }

  /** Pushes a destination; the device list is the root, so it clears the stack. */
  static push(route: string, param: Object | null = null): void {
    const stack: NavPathStack | null = AppNav.stack;
    if (stack === null) {
      return;
    }
    if (route === AppRoutes.DEVICE_LIST) {
      stack.clear(true);
      return;
    }
    stack.pushPathByName(route, param);
  }

  /**
   * 回到导航根（清空栈）。
   * 连接成功后使用：根内容会随连接态切换为控制页，设备列表不再回退。
   */
  static toRoot(): void {
    const stack: NavPathStack | null = AppNav.stack;
    if (stack === null) {
      return;
    }
    stack.clear(false);
  }

  static back(): void {
    const stack: NavPathStack | null = AppNav.stack;
    if (stack !== null && stack.size() > 0) {
      stack.pop();
    }
  }

  static depth(): number {
    const stack: NavPathStack | null = AppNav.stack;
    return stack === null ? 0 : stack.size();
  }
}
