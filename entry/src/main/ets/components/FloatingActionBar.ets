import { deviceInfo } from '@kit.BasicServicesKit';
import { AppTheme, alphaColor } from '../common/AppTheme';
import { MaterialPolicy } from '../common/MaterialPolicy';

/** 悬浮操作栏三态（docs/design.md 第 4 节）。 */
export enum ActionBarKind {
  PRIMARY = 0,
  SECONDARY = 1,
  DANGER = 2
}

/**
 * 每页唯一的悬浮主操作栏。
 *
 * - 主操作：强调色实底，不需要材质；
 * - 次操作 / 危险操作：透明 Toggle 承载系统材质，材质不可用（或总开关关闭）时回落
 *   CARD_BG + 0.5vp 淡亮边 + 轻阴影；
 * - 按压反馈统一用系统 clickEffect（0.96 缩放），不改布局。
 */
@Component
export struct FloatingActionBar {
  @Prop label: Resource = $r('app.string.reScan');
  @Prop icon: Resource = $r('sys.symbol.magnifyingglass');
  @Prop kind: number = ActionBarKind.PRIMARY;
  @Prop isEnabled: boolean = true;
  @Prop loading: boolean = false;
  @StorageProp('safeAreaBottomPx') safeAreaBottomPx: number = 0;
  onTap: () => void = () => {};

  /** 距屏底 = 系统手势区 + 设计令牌 20vp。 */
  private bottomMargin(): number {
    const inset: number = this.safeAreaBottomPx > 0
      ? this.getUIContext().px2vp(this.safeAreaBottomPx)
      : 0;
    return inset + AppTheme.BOTTOM_BAR_MARGIN;
  }

  private isPrimary(): boolean {
    return this.kind === ActionBarKind.PRIMARY;
  }

  /** 非主操作时是否真的能拿到材质（能力 + 总开关）。 */
  private materialOn(): boolean {
    return !this.isPrimary() && MaterialPolicy.immersive() && deviceInfo.apiAvailable('26.0.0');
  }

  private barBackground(): ResourceColor {
    if (this.isPrimary()) {
      return this.isEnabled ? AppTheme.ACCENT : alphaColor(AppTheme.ACCENT, 0.55);
    }
    return this.materialOn() ? Color.Transparent : AppTheme.CARD_BG;
  }

  private barForeground(): ResourceColor {
    if (this.isPrimary()) {
      return AppTheme.ON_ACCENT;
    }
    return this.kind === ActionBarKind.DANGER ? AppTheme.ERROR : AppTheme.TEXT_PRIMARY;
  }

  build() {
    Row() {
      Stack() {
        if (deviceInfo.apiAvailable('26.0.0')) {
          if (!this.isPrimary()) {
            Toggle({ type: ToggleType.Button, isOn: false })
              .width('100%')
              .height('100%')
              .borderRadius(AppTheme.BOTTOM_BAR_RADIUS)
              .clip(true)
              .backgroundColor(Color.Transparent)
              .selectedColor(Color.Transparent)
              .systemMaterial(MaterialPolicy.capsuleMaterial(alphaColor(AppTheme.ACCENT, 0.28)))
              .hitTestBehavior(HitTestMode.None)
          }
        }

        Row({ space: AppTheme.SPACE_SM }) {
          if (this.loading) {
            LoadingProgress()
              .width(AppTheme.ICON_LG)
              .height(AppTheme.ICON_LG)
              .color(this.barForeground())
          } else {
            SymbolGlyph(this.icon)
              .fontSize(AppTheme.ICON_MD)
              .fontColor([this.barForeground()])
          }
          Text(this.label)
            .fontSize(AppTheme.FONT_TITLE)
            .fontWeight(AppTheme.WEIGHT_MEDIUM)
            .fontColor(this.barForeground())
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .hitTestBehavior(HitTestMode.None)
      }
      .height(AppTheme.BOTTOM_BAR_HEIGHT)
      .borderRadius(AppTheme.BOTTOM_BAR_RADIUS)
      .constraintSize({ minWidth: AppTheme.BOTTOM_BAR_MIN_WIDTH })
      .padding({ left: AppTheme.SPACE_XL, right: AppTheme.SPACE_XL })
      .backgroundColor(this.barBackground())
      .border({
        width: this.isPrimary() || this.materialOn() ? 0 : AppTheme.FALLBACK_BORDER_WIDTH,
        color: AppTheme.FALLBACK_BORDER
      })
      .shadow(this.isPrimary() || this.materialOn() ? AppTheme.NO_SHADOW : AppTheme.FALLBACK_SHADOW)
      .enabled(this.isEnabled && !this.loading)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: AppTheme.PRESS_SCALE })
      .accessibilityText(this.label)
      .onClick(() => {
        if (this.isEnabled && !this.loading) {
          this.onTap();
        }
      })
    }
    .width('100%')
    .padding({ left: AppTheme.BOTTOM_BAR_SIDE, right: AppTheme.BOTTOM_BAR_SIDE })
    .margin({ bottom: this.bottomMargin() })
    .justifyContent(FlexAlign.Center)
  }
}
