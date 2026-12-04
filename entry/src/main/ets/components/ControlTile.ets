import { AppTheme } from '../common/AppTheme';

/** 控制页磁贴（原生紧凑样式：图标在上、标签在下，三列等分）。 */
@Component
export struct ControlTile {
  @Prop label: Resource = $r('app.string.personSetting');
  @Prop icon: Resource = $r('sys.symbol.gearshape');
  @Prop isEnabled: boolean = true;
  onTap: () => void = () => {};

  build() {
    Column({ space: AppTheme.SPACE_XS }) {
      SymbolGlyph(this.icon)
        .fontSize(AppTheme.ICON_LG)
        .fontColor([AppTheme.ACCENT])
      Text(this.label)
        .fontSize(AppTheme.FONT_CAPTION)
        .fontColor(AppTheme.TEXT_PRIMARY)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .height(AppTheme.CONTROL_TILE_HEIGHT)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .backgroundColor(AppTheme.CARD_BG)
    .borderRadius(AppTheme.ROW_RADIUS)
    .opacity(this.isEnabled ? 1 : 0.4)
    .enabled(this.isEnabled)
    .accessibilityText(this.label)
    .onClick(() => {
      if (this.isEnabled) {
        this.onTap();
      }
    })
  }
}
