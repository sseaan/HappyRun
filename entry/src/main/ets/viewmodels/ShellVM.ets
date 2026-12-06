/** 根级三个同层页面的下标。 */
export class ShellTab {
  static readonly DEVICES: number = 0;
  static readonly BEANS: number = 1;
  static readonly STATS: number = 2;
}

/**
 * 底部悬浮导航的选中态。
 *
 * 放在 AppStorage 而不是某个页面里：豆仓/记录页的根切换、清理设置后的回根页
 * 都需要跨页面切换，页面只订阅 `shellTab`。
 */
export class ShellVM {
  static readonly TAB: string = 'shellTab';

  static init(): void {
    if (AppStorage.get<number>(ShellVM.TAB) === undefined) {
      AppStorage.setOrCreate(ShellVM.TAB, ShellTab.DEVICES);
    }
  }

  static current(): number {
    const value: number | undefined = AppStorage.get<number>(ShellVM.TAB);
    return value === undefined ? ShellTab.DEVICES : value;
  }

  static select(tab: number): void {
    AppStorage.setOrCreate(ShellVM.TAB, tab);
  }
}
