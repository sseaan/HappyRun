import { window } from '@kit.ArkUI';

/**
 * 系统避让区（状态栏 / 手势条）统一入口。
 *
 * 窗口开启全屏布局后，HDS 标题栏会用 `avoidLayoutSafeArea` 自行避让；
 * 但“无标题栏 + 可滚动”的页面（设备列表大标题区）必须显式加上顶部留白，
 * 否则内容会滑到状态栏下面。这里把 px 存进 AppStorage，由页面按需换算。
 */
export class SafeArea {
  static readonly KEY_TOP_PX: string = 'safeAreaTopPx';
  static readonly KEY_BOTTOM_PX: string = 'safeAreaBottomPx';

  /** 在窗口创建后采集一次；失败时保持 0（页面退化为纯设计令牌留白）。 */
  static capture(windowStage: window.WindowStage): void {
    try {
      const mainWindow: window.Window = windowStage.getMainWindowSync();
      const avoidArea: window.AvoidArea =
        mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      AppStorage.setOrCreate(SafeArea.KEY_TOP_PX, avoidArea.topRect.height);
      AppStorage.setOrCreate(SafeArea.KEY_BOTTOM_PX, avoidArea.bottomRect.height);
    } catch (error) {
      AppStorage.setOrCreate(SafeArea.KEY_TOP_PX, 0);
      AppStorage.setOrCreate(SafeArea.KEY_BOTTOM_PX, 0);
    }
  }
}
