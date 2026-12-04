import { AppTheme } from '../common/AppTheme';
import { WorkMode } from '../domain/device-state';

class ModeOption {
  readonly mode: number;
  readonly label: Resource;
  readonly icon: Resource;

  constructor(mode: number, label: Resource, icon: Resource) {
    this.mode = mode;
    this.label = label;
    this.icon = icon;
  }
}

/** 顺序固定：加热萃取 → 萃取 → 加热（规格 2.1 / 10.2），不得调换。 */
function modeOptions(): ModeOption[] {
  return [
    new ModeOption(WorkMode.HOT_EXTRACTION, $r('app.string.heatingExtraction'), $r('sys.symbol.cup')),
    new ModeOption(WorkMode.EXTRACTION, $r('app.string.onlyExtraction'), $r('sys.symbol.drop')),
    new ModeOption(WorkMode.HOT_WATER, $r('app.string.onlyHeating'), $r('sys.symbol.flame'))
  ];
}

/**
 * 三个模式按钮（docs/design.md 6.3）：行内三等分、高 72vp、圆角 16vp。
 * 选中态：ACCENT_SOFT 底 + ACCENT 图标与文字 + 1vp 强调色描边（仅选中态允许描边）。
 */
@Component
export struct ModeButtons {
  @Prop selected: number = WorkMode.HOT_EXTRACTION;
  @Prop isEnabled: boolean = true;
  /** 工作中：当前模式保持，其余降透明但仍可点（点击由页面提示）。 */
  @Prop working: boolean = false;
  onSelect: (mode: number) => void = () => {};

  private itemColor(mode: number): ResourceColor {
    return this.selected === mode ? AppTheme.ACCENT : AppTheme.TEXT_SECONDARY;
  }

  private itemOpacity(mode: number): number {
    if (!this.isEnabled) {
      return 0.4;
    }
    if (this.working && this.selected !== mode) {
      return 0.4;
    }
    return 1;
  }

  @Builder
  modeButton(option: ModeOption) {
    Column({ space: 6 }) {
      SymbolGlyph(option.icon)
        .fontSize(AppTheme.MODE_ICON_SIZE)
        .fontColor([this.itemColor(option.mode)])
      Text(option.label)
        .fontSize(AppTheme.FONT_BODY)
        .fontColor(this.itemColor(option.mode))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .layoutWeight(1)
    .height(AppTheme.MODE_BUTTON_HEIGHT)
    .justifyContent(FlexAlign.Center)
    .borderRadius(AppTheme.MODE_BUTTON_RADIUS)
    .backgroundColor(this.selected === option.mode ? AppTheme.ACCENT_SOFT : AppTheme.CARD_BG)
    .border({
      width: this.selected === option.mode ? 1 : 0,
      color: AppTheme.ACCENT
    })
    .opacity(this.itemOpacity(option.mode))
    .enabled(this.isEnabled)
    .accessibilityText(option.label)
    .onClick(() => {
      if (this.isEnabled) {
        this.onSelect(option.mode);
      }
    })
  }

  build() {
    Row({ space: AppTheme.SPACE_SM }) {
      ForEach(modeOptions(), (option: ModeOption) => {
        this.modeButton(option)
      }, (option: ModeOption) => option.mode.toString())
    }
    .width('100%')
  }
}
