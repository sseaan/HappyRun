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
  /** 控制页的「健康管理」：杯数统计（已移回设备侧）。 */
  static readonly CUP_STATS: string = 'cup-stats';
  /** 设备控制页：NavDestination，标题栏用 HDS 原生返回键。 */
  static readonly CONTROL: string = 'control';
  static readonly MORE_SETTINGS: string = 'more-settings';
  static readonly APPOINTMENT: string = 'appointment';
  /** 豆子详情（param 为 Bean id）。 */
  static readonly BEAN_DETAIL: string = 'bean-detail';
  /** 豆子新增 / 编辑（param 为 Bean id，空串表示新增）。 */
  static readonly BEAN_EDIT: string = 'bean-edit';
  /** 添加咖啡记录（param 为可选 Bean id，用于「记一杯」预选豆子）。 */
  static readonly COFFEE_LOG_ADD: string = 'coffee-log-add';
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
    new RouteTarget(AppRoutes.SETTING, $r('app.string.personSetting'))
  ];
}

export function secondaryRouteTargets(): RouteTarget[] {
  return [
    new RouteTarget(AppRoutes.CONNECT, $r('app.string.connectPageTitle')),
    new RouteTarget(AppRoutes.SETTING, $r('app.string.personSetting'))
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
  static push(route: string, param: string | null = null): void {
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

  /** 清空栈并放入一个新的目标（连接成功后进入控制页，避免返回连接过渡页）。 */
  static resetTo(route: string, param: string | null = null): void {
    const stack: NavPathStack | null = AppNav.stack;
    if (stack === null) {
      return;
    }
    stack.clear(false);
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
