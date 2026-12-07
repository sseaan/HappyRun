import { deviceInfo } from '@kit.BasicServicesKit';
import { AppTheme, alphaColor } from '../common/AppTheme';
import { MaterialPolicy } from '../common/MaterialPolicy';

/** 胶囊兜底底色：材质不可用（或选中实底）时使用。 */
export enum CapsuleFill {
  Card = 0,
  Track = 1,
  AccentSoft = 2,
  /** 图片/渐变底上的按钮：材质不可用时用半透明白兜底。 */
  OnImage = 3
}

/**
 * 玻璃胶囊：系统沉浸材质承载（docs/design.md 3.3 / 3.4）。
 *
 * 用透明 `Toggle` 承载 `systemMaterial`，内容通过 `@BuilderParam` 作为兄弟节点叠在上面；
 * 材质不可用（开关关闭 / 设备不支持 / 低于 API 26）时回落到胶囊底色，
 * 悬浮类控件再补 0.5vp 淡亮边 + 轻阴影，保证「材质消失后仍可见可点」。
 *
 * `solid` 用于选中态实底：有实底就不再叠材质，避免“材质层上盖不透明色”。
 */
@Component
export struct GlassCapsule {
  /** 固定宽度（vp）；0 表示铺满父容器。 */
  @Prop fixedWidth: number = 0;
  @Prop capsuleHeight: number = AppTheme.FIELD_HEIGHT;
  @Prop capsuleRadius: number = AppTheme.CHIP_RADIUS;
  /** Row 子项等分用；0 表示不参与权重。 */
  @Prop weight: number = 0;
  @Prop capsuleFill: number = CapsuleFill.Card;
  /** 选中态实底：不再渲染材质层。 */
  @Prop solid: boolean = false;
  /** 悬浮控件（与底栏同类）在材质降级时补亮边与阴影。 */
  @Prop floating: boolean = false;
  @Prop accentOpacity: number = 0.28;
  @BuilderParam content: () => void = this.emptyContent;

  @Builder
  emptyContent() {
  }

  private glassOn(): boolean {
    return !this.solid && MaterialPolicy.immersive() && deviceInfo.apiAvailable('26.0.0');
  }

  private fillColor(): ResourceColor {
    if (this.capsuleFill === CapsuleFill.Track) {
      return AppTheme.GAUGE_TRACK;
    }
    if (this.capsuleFill === CapsuleFill.AccentSoft) {
      return AppTheme.ACCENT_SOFT;
    }
    if (this.capsuleFill === CapsuleFill.OnImage) {
      return alphaColor('#FFFFFF', 0.86);
    }
    return AppTheme.CARD_BG;
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (deviceInfo.apiAvailable('26.0.0')) {
        if (this.glassOn()) {
          Toggle({ type: ToggleType.Button, isOn: false })
            .width('100%')
            .height('100%')
            .borderRadius(this.capsuleRadius)
            .clip(true)
            .backgroundColor(Color.Transparent)
            .selectedColor(Color.Transparent)
            .systemMaterial(MaterialPolicy.capsuleMaterial(alphaColor(AppTheme.ACCENT, this.accentOpacity)))
            .hitTestBehavior(HitTestMode.None)
        }
      }

      this.content()
    }
    // fixedWidth > 0 时定宽；否则交给内容（layoutWeight 由父容器分配）。
    .width(this.fixedWidth > 0 ? this.fixedWidth : undefined)
    .height(this.capsuleHeight)
    .layoutWeight(this.weight)
    .borderRadius(this.capsuleRadius)
    .backgroundColor(this.glassOn() ? Color.Transparent : this.fillColor())
    .border({
      width: this.floating && !this.glassOn() ? AppTheme.FALLBACK_BORDER_WIDTH : 0,
      color: AppTheme.FALLBACK_BORDER
    })
    .shadow(this.floating && !this.glassOn() ? AppTheme.FALLBACK_SHADOW : AppTheme.NO_SHADOW)
  }
}
