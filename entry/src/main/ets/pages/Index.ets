import { HdsNavDestination, HdsNavigation, HdsNavigationTitleMode } from '@kit.UIDesignKit';
import { AppRoutes, AppNav } from '../common/AppRoutes';
import { AppTheme } from '../common/AppTheme';
import { immersiveTitleBar } from '../common/HdsTitleBar';
import { DeviceListVM } from '../viewmodels/DeviceListVM';
import { DeviceService } from '../services/device-service';
import { ConnectVM } from '../viewmodels/ConnectVM';
import { ControlVM } from '../viewmodels/ControlVM';
import { DeviceParamsVM } from '../viewmodels/DeviceParamsVM';
import { DeviceListPage } from './DeviceListPage';
import { ConnectPage } from './ConnectPage';
import { ControlPage } from './ControlPage';
import { SettingPage } from './SettingPage';
import { StatsPage } from './StatsPage';
import { CupStatsPage } from './CupStatsPage';
import { BeanEditPage } from './BeanEditPage';
import { BeanDetailPage } from './BeanDetailPage';
import { CoffeeLogEditPage } from './CoffeeLogEditPage';
import { MoreSettingsPage } from './MoreSettingsPage';
import { AppointmentPage } from './AppointmentPage';
import { BeanCellarPage } from './BeanCellarPage';
import { AppointmentVM } from '../viewmodels/AppointmentVM';
import { CupStatsVM } from '../viewmodels/CupStatsVM';
import { BeanVM } from '../viewmodels/BeanVM';
import { ShellTab, ShellVM } from '../viewmodels/ShellVM';
import { FloatingTabBar } from '../components/FloatingTabBar';
import { DeviceAddSheet } from '../components/DeviceAddSheet';
import { AddSheetMode, AddSheetVM } from '../viewmodels/AddSheetVM';
import { CoffeeLogVM } from '../viewmodels/CoffeeLogVM';
import { LibraryVM } from '../viewmodels/LibraryVM';

const LIBRARY_READY: number = 2;
const LIBRARY_FAILED: number = 3;
const SHEET_DISMISS_OFFSET: number = 56;

/**
 * 唯一 Activity 级页面：持有 NavPathStack。
 *
 * 导航根现在是三个同层页面（设备 / 豆仓 / 记录）的壳，底部是悬浮导航栏；
 * 控制页、连接过渡、设置、豆子编辑都是 NavDestination，返回统一用 HDS 原生返回键。
 *
 * 设计约束（AGENT.md 第 4 节）：
 * - 页面不直接持有计时器或模拟状态；
 * - 路由集中在 AppRoutes/routeMap，页面通过 AppNav 跳转。
 */
@Entry
@Component
struct Index {
  private stack: NavPathStack = new NavPathStack();
  private swiperController: SwiperController = new SwiperController();
  /** Swiper 实际停留的下标：只有外部切页才驱动 changeIndex，避免拖动后又被补一次动画。 */
  private swiperIndex: number = ShellTab.DEVICES;
  @StorageProp('shellTab') @Watch('onTabChanged') tab: number = ShellTab.DEVICES;
  @StorageProp('addSheetMode') @Watch('onSheetMode') sheetMode: number = AddSheetMode.NONE;
  @StorageProp('libraryState') libraryState: number = 0;
  @StorageProp('safeAreaTopPx') safeAreaTopPx: number = 0;
  /** 自定义底部卡片是否显示。 */
  @State private sheetVisible: boolean = false;

  onSheetMode(): void {
    const nextVisible: boolean = this.sheetMode !== AddSheetMode.NONE;
    if (!nextVisible) {
      DeviceListVM.cancelScan();
    }
    this.sheetVisible = nextVisible;
  }

  /** 外部切换 tab（记录页/健康管理、清理设置）时同步根 Swiper；底栏点击也只走这一条路。 */
  onTabChanged(): void {
    if (this.tab === this.swiperIndex) {
      return;
    }
    this.swiperIndex = this.tab;
    this.swiperController.changeIndex(this.tab, true);
  }

  private closeSheet(): void {
    // 点遮罩/拖拽/系统返回/卡片关闭都通过这里收起，先取消本轮扫描。
    DeviceListVM.cancelScan();
    this.sheetVisible = false;
    AddSheetVM.close();
  }

  aboutToAppear(): void {
    DeviceListVM.init();
    ConnectVM.init();
    DeviceParamsVM.init();
    ControlVM.init();
    CupStatsVM.init();
    BeanVM.init();
    CoffeeLogVM.init();
    LibraryVM.load();
    AddSheetVM.init();
    ShellVM.init();
    AppointmentVM.init();
    AppointmentVM.startWatch();
    AppNav.attach(this.stack);
    this.swiperIndex = this.tab;
    this.sheetVisible = this.sheetMode !== AddSheetMode.NONE;
  }

  aboutToDisappear(): void {
    DeviceListVM.cancelScan();
  }

  onBackPress(): boolean {
    if (this.sheetMode !== AddSheetMode.NONE) {
      AddSheetVM.close();
      DeviceListVM.cancelScan();
      DeviceService.cancelScan();
      return true;
    }
    return false;
  }

  private libraryReady(): boolean {
    return this.libraryState === LIBRARY_READY;
  }

  private topInset(): number {
    if (this.safeAreaTopPx <= 0) {
      return AppTheme.SPACE_LG;
    }
    return this.getUIContext().px2vp(this.safeAreaTopPx) + AppTheme.SPACE_LG;
  }

  @Builder
  libraryStateCard(compact: boolean) {
    Column({ space: AppTheme.SPACE_MD }) {
      if (this.libraryState === LIBRARY_FAILED) {
        SymbolGlyph($r('sys.symbol.exclamationmark_triangle'))
          .fontSize(compact ? AppTheme.ICON_LG : AppTheme.EMPTY_ART_ICON)
          .fontColor([AppTheme.ERROR])
        Text($r('app.string.libraryLoadFailedTitle'))
          .fontSize(compact ? AppTheme.FONT_TITLE : AppTheme.FONT_HEADING)
          .fontWeight(AppTheme.WEIGHT_MEDIUM)
          .fontColor(AppTheme.TEXT_PRIMARY)
        Text($r('app.string.libraryLoadFailedHint'))
          .fontSize(compact ? AppTheme.FONT_CAPTION : AppTheme.FONT_BODY)
          .fontColor(AppTheme.TEXT_SECONDARY)
          .textAlign(TextAlign.Center)
        Button($r('app.string.retryTitle'))
          .height(AppTheme.RECOMMENDED_TOUCH)
          .fontSize(compact ? AppTheme.FONT_BODY : AppTheme.FONT_TITLE)
          .fontWeight(AppTheme.WEIGHT_MEDIUM)
          .fontColor(AppTheme.ON_ACCENT)
          .backgroundColor(AppTheme.ACCENT)
          .borderRadius(AppTheme.RECOMMENDED_TOUCH / 2)
          .constraintSize({ minWidth: AppTheme.BOTTOM_BAR_MIN_WIDTH })
          .onClick(() => {
            LibraryVM.load();
          })
      } else {
        LoadingProgress()
          .width(AppTheme.LOADING_INDICATOR)
          .height(AppTheme.LOADING_INDICATOR)
          .color(AppTheme.ACCENT)
        Text($r('app.string.libraryLoadingTitle'))
          .fontSize(compact ? AppTheme.FONT_TITLE : AppTheme.FONT_HEADING)
          .fontWeight(AppTheme.WEIGHT_MEDIUM)
          .fontColor(AppTheme.TEXT_PRIMARY)
        Text($r('app.string.libraryLoadingHint'))
          .fontSize(compact ? AppTheme.FONT_CAPTION : AppTheme.FONT_BODY)
          .fontColor(AppTheme.TEXT_SECONDARY)
          .textAlign(TextAlign.Center)
      }
    }
    .width('100%')
    .padding(AppTheme.CARD_PADDING)
    .backgroundColor(AppTheme.CARD_BG)
    .borderRadius(AppTheme.CARD_RADIUS)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  libraryStateView(pageTitle: Resource) {
    Column({ space: AppTheme.SPACE_LG }) {
      Text(pageTitle)
        .fontSize(AppTheme.FONT_DISPLAY)
        .fontWeight(AppTheme.WEIGHT_BOLD)
        .fontColor(AppTheme.TEXT_PRIMARY)
        .width('100%')
      this.libraryStateCard(false)
    }
    .width('100%')
    .height('100%')
    .padding({
      left: AppTheme.PAGE_PADDING,
      right: AppTheme.PAGE_PADDING,
      top: this.topInset(),
      bottom: AppTheme.CONTENT_BOTTOM_INSET_TABS
    })
    .backgroundColor(AppTheme.BG)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  libraryBlockedDestination() {
    HdsNavDestination() {
      this.libraryStateView($r('app.string.libraryDataTitle'))
    }
    .hideTitleBar(true)
  }

  @Builder
  routeMap(name: string, param: Object) {
    if (name === AppRoutes.BEAN_DETAIL || name === AppRoutes.BEAN_EDIT ||
      name === AppRoutes.COFFEE_LOG_ADD || name === AppRoutes.COFFEE_LOG_EDIT) {
      if (!this.libraryReady()) {
        this.libraryBlockedDestination()
      } else if (name === AppRoutes.BEAN_DETAIL) {
        BeanDetailPage({ beanId: this.routeParam(param) })
      } else if (name === AppRoutes.BEAN_EDIT) {
        BeanEditPage({ beanId: this.routeParam(param) })
      } else if (name === AppRoutes.COFFEE_LOG_ADD) {
        CoffeeLogEditPage({ initialBeanId: this.routeParam(param) })
      } else {
        CoffeeLogEditPage({ initialLogId: this.routeParam(param) })
      }
    } else if (name === AppRoutes.CONNECT) {
      ConnectPage({ fromControl: false })
    } else if (name === AppRoutes.RECONNECT) {
      ConnectPage({ fromControl: true })
    } else if (name === AppRoutes.CONTROL) {
      ControlPage()
    } else if (name === AppRoutes.SETTING) {
      SettingPage()
    } else if (name === AppRoutes.CUP_STATS) {
      CupStatsPage()
    } else if (name === AppRoutes.MORE_SETTINGS) {
      MoreSettingsPage()
    } else if (name === AppRoutes.APPOINTMENT) {
      AppointmentPage()
    }
  }

  /** 路由 param 可能是 null（未传）或 id 字符串。 */
  private routeParam(param: Object): string {
    const text: string = String(param);
    return text === 'undefined' || text === 'null' ? '' : text;
  }

  @Builder
  addMenuRow(kind: number, icon: Resource, title: Resource, desc: Resource) {
    Row({ space: AppTheme.SPACE_MD }) {
      Stack() {
        SymbolGlyph(icon)
          .fontSize(AppTheme.ICON_LG)
          .fontColor([AppTheme.ACCENT])
      }
      .width(AppTheme.BEAN_THUMB_SIZE)
      .height(AppTheme.BEAN_THUMB_SIZE)
      .borderRadius(AppTheme.ROW_RADIUS)
      .backgroundColor(AppTheme.ACCENT_SOFT)

      Column({ space: AppTheme.SPACE_XS }) {
        Text(title)
          .fontSize(AppTheme.FONT_TITLE)
          .fontWeight(AppTheme.WEIGHT_MEDIUM)
          .fontColor(AppTheme.TEXT_PRIMARY)
        Text(desc)
          .fontSize(AppTheme.FONT_CAPTION)
          .fontColor(AppTheme.TEXT_TERTIARY)
          .maxLines(1)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(AppTheme.ICON_SM)
        .fontColor([AppTheme.TEXT_TERTIARY])
    }
    .width('100%')
    .padding(AppTheme.CARD_PADDING)
    .backgroundColor(AppTheme.CARD_BG)
    .borderRadius(AppTheme.CARD_RADIUS)
    .accessibilityText(title)
    .onClick(() => {
      this.closeSheet();
      if (kind === 1) {
        AppNav.push(AppRoutes.BEAN_EDIT, '');
      } else {
        AppNav.push(AppRoutes.COFFEE_LOG_ADD, '');
      }
    })
  }

  @Builder
  addMenu() {
    Column({ space: AppTheme.SPACE_MD }) {
      Row({ space: AppTheme.SPACE_SM }) {
        Text($r('app.string.addMenuTitle'))
          .fontSize(AppTheme.FONT_HEADING)
          .fontWeight(AppTheme.WEIGHT_BOLD)
          .fontColor(AppTheme.TEXT_PRIMARY)
          .layoutWeight(1)
        Stack() {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(AppTheme.ICON_MD)
            .fontColor([AppTheme.TEXT_SECONDARY])
        }
        .width(AppTheme.MIN_TOUCH)
        .height(AppTheme.MIN_TOUCH)
        .borderRadius(AppTheme.MIN_TOUCH / 2)
        .backgroundColor(AppTheme.GAUGE_TRACK)
        .accessibilityText($r('app.string.cancelTitle'))
        .onClick(() => {
          this.closeSheet();
        })
      }
      .width('100%')
      .padding({ top: AppTheme.SPACE_SM, bottom: AppTheme.SPACE_XS })

      if (this.libraryReady()) {
        this.addMenuRow(1, $r('sys.symbol.bag_fill'), $r('app.string.addMenuBean'),
          $r('app.string.addMenuBeanDesc'))
        this.addMenuRow(2, $r('sys.symbol.bolt_fill'), $r('app.string.addMenuLog'),
          $r('app.string.addMenuLogDesc'))
      } else {
        this.libraryStateCard(true)
      }
    }
    .width('100%')
    .padding({
      left: AppTheme.PAGE_PADDING,
      right: AppTheme.PAGE_PADDING,
      bottom: AppTheme.SPACE_XL
    })
    .backgroundColor(AppTheme.BG)
  }

  @Builder
  addSheetContent() {
    if (this.sheetMode === AddSheetMode.MENU) {
      this.addMenu()
    } else if (this.sheetMode === AddSheetMode.DEVICE) {
      DeviceAddSheet({
        onClose: (added: boolean) => {
          this.closeSheet();
        }
      })
    }
  }

  @Builder
  sheetHandle() {
    Row() {
      Row()
        .width(AppTheme.SHEET_HANDLE_WIDTH)
        .height(AppTheme.SHEET_HANDLE_HEIGHT)
        .borderRadius(AppTheme.SHEET_HANDLE_HEIGHT / 2)
        .backgroundColor(AppTheme.GAUGE_TRACK)
    }
    .width('100%')
    .height(AppTheme.SPACE_XL)
    .justifyContent(FlexAlign.Center)
    .gesture(
      PanGesture({ direction: PanDirection.Down, distance: AppTheme.SPACE_SM })
        .onActionEnd((event: GestureEvent) => {
          if (event.offsetY > SHEET_DISMISS_OFFSET) {
            this.closeSheet();
          }
        })
    )
  }

  @Builder
  sheetOverlay() {
    Stack({ alignContent: Alignment.Bottom }) {
      Row()
        .width('100%')
        .height('100%')
        .backgroundColor(AppTheme.SCRIM)
        .onClick(() => {
          this.closeSheet();
        })
        .transition(TransitionEffect.OPACITY.animation({ duration: 150 }))

      if (this.sheetMode === AddSheetMode.MENU) {
        Column() {
          this.sheetHandle()
          this.addSheetContent()
        }
        .width('100%')
        .backgroundColor(AppTheme.BG)
        .borderRadius({ topLeft: AppTheme.SHEET_RADIUS, topRight: AppTheme.SHEET_RADIUS })
        .transition(TransitionEffect.move(TransitionEdge.BOTTOM)
          .animation({ duration: 250, curve: Curve.EaseOut }))
      } else {
        Column() {
          this.sheetHandle()
          Column() {
            this.addSheetContent()
          }
          .width('100%')
          .layoutWeight(1)
        }
        .width('100%')
        .height('64%')
        .backgroundColor(AppTheme.BG)
        .borderRadius({ topLeft: AppTheme.SHEET_RADIUS, topRight: AppTheme.SHEET_RADIUS })
        .transition(TransitionEffect.move(TransitionEdge.BOTTOM)
          .animation({ duration: 250, curve: Curve.EaseOut }))
      }
    }
    .width('100%')
    .height('100%')
  }

  build() {
    HdsNavigation(this.stack) {
      Stack({ alignContent: Alignment.Bottom }) {
        // 根 Swiper：三个根页左右滑动切换，带 280ms 原生位移动画。
        Swiper(this.swiperController) {
          DeviceListPage()
          Stack() {
            if (this.libraryReady()) {
              BeanCellarPage()
            } else {
              this.libraryStateView($r('app.string.beanCellarTitle'))
            }
          }
          .width('100%')
          .height('100%')

          Stack() {
            if (this.libraryReady()) {
              StatsPage()
            } else {
              this.libraryStateView($r('app.string.recordTab'))
            }
          }
          .width('100%')
          .height('100%')
        }
        .indicator(false)
        .loop(false)
        .disableSwipe(false)
        .duration(280)
        .curve(Curve.EaseOut)
        .width('100%')
        .height('100%')
        .onChange((index: number) => {
          this.swiperIndex = index;
          ShellVM.select(index);
        })

        FloatingTabBar({
          selected: this.tab,
          onSelect: (index: number) => {
            // 只改选中态：切页统一由 onTabChanged 驱动，不得在此再调 changeIndex。
            ShellVM.select(index);
          },
          onAdd: () => {
            AddSheetVM.openMenu();
          }
        })

        if (this.sheetVisible) {
          this.sheetOverlay()
        }
      }
      .width('100%')
      .height('100%')
    }
    .titleBar(immersiveTitleBar($r('app.string.controlTitle')))
    .titleMode(HdsNavigationTitleMode.MINI)
    // 根页面各自画大标题；HDS 标题栏只给 NavDestination 用。
    .hideTitleBar(true)
    .mode(NavigationMode.Stack)
    .navDestination(this.routeMap)
    .hideBackButton(true)
    .backgroundColor(AppTheme.BG)
    .width('100%')
    .height('100%')
  }
}
