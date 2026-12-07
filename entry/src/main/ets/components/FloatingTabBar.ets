import { deviceInfo } from '@kit.BasicServicesKit';
import { AppTheme, alphaColor } from '../common/AppTheme';
import { MaterialPolicy } from '../common/MaterialPolicy';
import { ShellTab } from '../viewmodels/ShellVM';

/**
 * 底部悬浮导航栏（设备 / 豆仓 / 记录三个同层页面）。
 *
 * 与 FloatingActionBar 使用同一套承载方式：透明 Toggle 承载系统沉浸材质，
 * 材质不可用时回落 CARD_BG + 0.5vp 淡亮边 + 轻阴影（docs/design.md 3.4）。
 * 内容层不设不透明底色，避免“有材质却看不见光感”。
 */
@Component
export struct FloatingTabBar {
  @Prop selected: number = ShellTab.DEVICES;
  @StorageProp('safeAreaBottomPx') safeAreaBottomPx: number = 0;
  onSelect: (index: number) => void = () => {};
  onAdd: () => void = () => {};

  private bottomMargin(): number {
    const inset: number = this.safeAreaBottomPx > 0
      ? this.getUIContext().px2vp(this.safeAreaBottomPx)
      : 0;
    return inset + AppTheme.TAB_BAR_MARGIN;
  }

  private materialOn(): boolean {
    return MaterialPolicy.immersive() && deviceInfo.apiAvailable('26.0.0');
  }

  private itemColor(index: number): ResourceColor {
    return this.selected === index ? AppTheme.ACCENT : AppTheme.TEXT_SECONDARY;
  }

  @Builder
  tabItem(index: number, label: Resource, icon: Resource) {
    Column({ space: 2 }) {
      SymbolGlyph(icon)
        .fontSize(AppTheme.ICON_LG)
        .fontColor([this.itemColor(index)])
      Text(label)
        .fontSize(AppTheme.FONT_TINY)
        .fontWeight(this.selected === index ? AppTheme.WEIGHT_MEDIUM : AppTheme.WEIGHT_REGULAR)
        .fontColor(this.itemColor(index))
        .maxLines(1)
    }
    .layoutWeight(1)
    .height(AppTheme.TAB_BAR_HEIGHT)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .accessibilityText(label)
    .onClick(() => {
      if (this.selected !== index) {
        this.onSelect(index);
      }
    })
  }

  build() {
    Row() {
      Stack() {
        if (deviceInfo.apiAvailable('26.0.0')) {
          if (this.materialOn()) {
            Toggle({ type: ToggleType.Button, isOn: false })
              .width('100%')
              .height('100%')
              .borderRadius(AppTheme.TAB_BAR_RADIUS)
              .clip(true)
              .backgroundColor(Color.Transparent)
              .selectedColor(Color.Transparent)
              .systemMaterial(MaterialPolicy.capsuleMaterial(alphaColor(AppTheme.ACCENT, 0.28)))
              .hitTestBehavior(HitTestMode.None)
          }
        }

        Row() {
          this.tabItem(ShellTab.DEVICES, $r('app.string.deviceTab'), $r('sys.symbol.cup_fill'))
          this.tabItem(ShellTab.BEANS, $r('app.string.beanTab'), $r('sys.symbol.bag_fill'))
          this.tabItem(ShellTab.STATS, $r('app.string.recordTab'), $r('sys.symbol.ranking'))
        }
        .width('100%')
        .height('100%')
      }
      .layoutWeight(1)
      .height(AppTheme.TAB_BAR_HEIGHT)
      .borderRadius(AppTheme.TAB_BAR_RADIUS)
      .backgroundColor(this.materialOn() ? Color.Transparent : AppTheme.CARD_BG)
      .border({
        width: this.materialOn() ? 0 : AppTheme.FALLBACK_BORDER_WIDTH,
        color: AppTheme.FALLBACK_BORDER
      })
      .shadow(this.materialOn() ? AppTheme.NO_SHADOW : AppTheme.FALLBACK_SHADOW)

      // 右侧圆形加号：添加设备 / 咖啡豆 / 咖啡记录
      Stack() {
        if (deviceInfo.apiAvailable('26.0.0')) {
          if (this.materialOn()) {
            Toggle({ type: ToggleType.Button, isOn: false })
              .width('100%')
              .height('100%')
              .borderRadius(AppTheme.TAB_BAR_HEIGHT / 2)
              .clip(true)
              .backgroundColor(Color.Transparent)
              .selectedColor(Color.Transparent)
              .systemMaterial(MaterialPolicy.capsuleMaterial(alphaColor(AppTheme.ACCENT, 0.28)))
              .hitTestBehavior(HitTestMode.None)
          }
        }

        SymbolGlyph($r('sys.symbol.plus'))
          .fontSize(AppTheme.ICON_LG)
          .fontColor([AppTheme.ACCENT])
          .hitTestBehavior(HitTestMode.None)
      }
      .width(AppTheme.TAB_BAR_HEIGHT)
      .height(AppTheme.TAB_BAR_HEIGHT)
      // 显式间距：不依赖 Row({ space })，避免胶囊吃掉间隙后与加号叠在一起。
      .margin({ left: AppTheme.SPACE_SM })
      .borderRadius(AppTheme.TAB_BAR_HEIGHT / 2)
      .backgroundColor(this.materialOn() ? Color.Transparent : AppTheme.CARD_BG)
      .border({
        width: this.materialOn() ? 0 : AppTheme.FALLBACK_BORDER_WIDTH,
        color: AppTheme.FALLBACK_BORDER
      })
      .shadow(this.materialOn() ? AppTheme.NO_SHADOW : AppTheme.FALLBACK_SHADOW)
      .accessibilityText($r('app.string.addAction'))
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: AppTheme.PRESS_SCALE })
      .onClick(() => {
        this.onAdd();
      })
    }
    .width('100%')
    .padding({ left: AppTheme.TAB_BAR_SIDE, right: AppTheme.TAB_BAR_SIDE })
    .margin({ bottom: this.bottomMargin() })
  }
}
