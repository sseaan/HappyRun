/**
 * App-level design tokens (single source: docs/design.md 第 2 节).
 *
 * Rules kept here on purpose:
 * - spacing / radius / font sizes are plain numbers on a 4vp grid;
 * - colors are HarmonyOS semantic tokens so light & dark mode follow the system;
 * - only one accent color is introduced, and its translucent variants are derived
 *   from it instead of being declared twice.
 */

/** Derives a translucent variant from a `#RRGGBB` color. */
export function alphaColor(color: string, alpha: number): string {
  const hex: string = color.startsWith('#') ? color.substring(1) : color;
  if (hex.length !== 6) {
    return color;
  }
  const r: number = Number.parseInt(hex.substring(0, 2), 16);
  const g: number = Number.parseInt(hex.substring(2, 4), 16);
  const b: number = Number.parseInt(hex.substring(4, 6), 16);
  if (Number.isNaN(r) || Number.isNaN(g) || Number.isNaN(b)) {
    return color;
  }
  const safeAlpha: number = Math.max(0, Math.min(1, alpha));
  return `rgba(${r}, ${g}, ${b}, ${safeAlpha})`;
}

export class AppTheme {
  // —— 间距与尺寸（4vp 网格）——
  static readonly SPACE_XS: number = 4;
  static readonly SPACE_SM: number = 8;
  static readonly SPACE_MD: number = 12;
  static readonly SPACE_LG: number = 16;
  static readonly SPACE_XL: number = 24;
  static readonly PAGE_PADDING: number = 16;
  static readonly CARD_RADIUS: number = 20;
  static readonly CARD_PADDING: number = 16;
  static readonly ROW_RADIUS: number = 16;
  static readonly TITLE_BAR_HEIGHT: number = 56;
  // HDS 悬浮标题栏会盖住内容，可滚动页面统一用这个上边距避让。
  static readonly TITLE_BAR_CONTENT_INSET: number = 96;
  static readonly BOTTOM_BAR_HEIGHT: number = 56;
  static readonly BOTTOM_BAR_MARGIN: number = 20;
  static readonly BOTTOM_BAR_SIDE: number = 16;
  static readonly BOTTOM_BAR_MIN_WIDTH: number = 200;
  static readonly BOTTOM_BAR_RADIUS: number = 28;
  static readonly CONTENT_BOTTOM_INSET: number = 104;
  // 底部悬浮导航栏（豆仓 / 设备 / 记录三个根页），内容需多留一段避让。
  static readonly TAB_BAR_HEIGHT: number = 56;
  static readonly TAB_BAR_RADIUS: number = 28;
  static readonly TAB_BAR_MARGIN: number = 20;
  static readonly TAB_BAR_SIDE: number = 16;
  static readonly CONTENT_BOTTOM_INSET_TABS: number = 128;
  static readonly CHIP_HEIGHT: number = 40;
  static readonly CHIP_RADIUS: number = 20;
  static readonly FIELD_HEIGHT: number = 44;
  static readonly STEPPER_BUTTON_SIZE: number = 40;
  static readonly BEAN_THUMB_SIZE: number = 40;
  /** 豆仓堆叠卡片底色（依次用于不同豆子，文字统一白色）。 */
  static readonly BEAN_PALETTE: string[] = [
    '#5F7A62',
    '#A56A7A',
    '#6B5140',
    '#5B7467',
    '#5A7085',
    '#8A7455'
  ];
  static readonly ON_BEAN_CARD: string = '#FFFFFF';
  static readonly BEAN_HERO: string = '#4F3B2E';
  static readonly BEAN_CARD_HEIGHT: number = 196;
  static readonly BEAN_CARD_STEP: number = 70;
  static readonly STAGE_BAR_HEIGHT: number = 6;
  static readonly STAGE_MARKER_SIZE: number = 10;
  /** 底部弹出的添加卡片。 */
  static readonly SHEET_RADIUS: number = 24;
  static readonly SHEET_HANDLE_WIDTH: number = 36;
  static readonly SHEET_HANDLE_HEIGHT: number = 4;
  /** 记录页日历格子高度。 */
  static readonly CALENDAR_CELL_HEIGHT: number = 44;
  static readonly MIN_TOUCH: number = 40;
  static readonly RECOMMENDED_TOUCH: number = 48;
  static readonly ICON_SM: number = 16;
  static readonly ICON_MD: number = 20;
  static readonly ICON_LG: number = 24;
  static readonly PRESS_SCALE: number = 0.96;
  static readonly DEVICE_THUMB_SIZE: number = 56;
  static readonly DEVICE_THUMB_ICON: number = 28;
  static readonly STATUS_DOT_SIZE: number = 8;
  static readonly EMPTY_ART_SIZE: number = 96;
  static readonly EMPTY_ART_ICON: number = 36;
  static readonly LOADING_INDICATOR: number = 36;
  static readonly CONNECT_ART_SIZE: number = 72;
  static readonly STAGE_SEGMENT_WIDTH: number = 56;
  static readonly STAGE_SEGMENT_HEIGHT: number = 4;
  static readonly TEMP_RING_MAX_SIZE: number = 240;
  static readonly TEMP_RING_STROKE: number = 10;
  static readonly MODE_BUTTON_HEIGHT: number = 72;
  static readonly MODE_BUTTON_RADIUS: number = 16;
  static readonly MODE_ICON_SIZE: number = 24;
  static readonly WATERMARK_SIZE: number = 120;
  static readonly INFO_CARD_HEIGHT: number = 120;
  static readonly SETTING_ROW_HEIGHT: number = 56;
  static readonly PICKER_HEIGHT: number = 200;
  /** 保存/恢复时的半透明遮罩。 */
  static readonly SCRIM: string = 'rgba(0, 0, 0, 0.18)';
  static readonly GAUGE_TRACK: ResourceColor = $r('sys.color.ohos_id_color_button_normal');
  /** Canvas 绘制需要具体颜色值。 */
  static readonly GAUGE_TRACK_CANVAS: string = 'rgba(120, 120, 128, 0.24)';
  static readonly GAUGE_DOT_SIZE: number = 10;
  static readonly BATTERY_RING_SIZE: number = 44;
  static readonly BATTERY_RING_STROKE: number = 4;
  static readonly POWER_BUTTON_SIZE: number = 56;
  static readonly UNIT_BUTTON_SIZE: number = 44;
  static readonly CONTROL_TILE_HEIGHT: number = 72;
  static readonly STAT_BAR_MAX_HEIGHT: number = 96;
  static readonly STAT_BAR_WIDTH: number = 18;
  static readonly COMPACT_WHEEL_HEIGHT: number = 176;
  static readonly TIME_WHEEL_HEIGHT: number = 144;
  static readonly ALTITUDE_CELL_WIDTH: number = 48;
  static readonly TAB_INDICATOR_WIDTH: number = 24;
  static readonly TAB_INDICATOR_HEIGHT: number = 3;

  // —— 字号 ——
  static readonly FONT_TINY: number = 10;
  static readonly FONT_CAPTION: number = 12;
  static readonly FONT_BODY: number = 14;
  static readonly FONT_TITLE: number = 16;
  static readonly FONT_HEADING: number = 20;
  static readonly FONT_DISPLAY: number = 28;
  static readonly FONT_HERO: number = 44;
  static readonly WEIGHT_REGULAR: FontWeight = FontWeight.Normal;
  static readonly WEIGHT_MEDIUM: FontWeight = FontWeight.Medium;
  static readonly WEIGHT_BOLD: FontWeight = FontWeight.Bold;

  // —— 颜色 ——
  static readonly TEXT_PRIMARY: ResourceColor = $r('sys.color.font_primary');
  static readonly TEXT_SECONDARY: ResourceColor = $r('sys.color.font_secondary');
  static readonly TEXT_TERTIARY: ResourceColor = $r('sys.color.font_tertiary');
  static readonly BG: ResourceColor = $r('sys.color.ohos_id_color_sub_background');
  static readonly CARD_BG: ResourceColor = $r('sys.color.ohos_id_color_card_bg');
  static readonly DIVIDER: ResourceColor = $r('sys.color.ohos_id_color_list_separator');
  static readonly ACCENT: string = '#C4703C';
  static readonly ACCENT_SOFT: string = alphaColor(AppTheme.ACCENT, 0.12);
  static readonly ACCENT_TRACK: string = alphaColor(AppTheme.ACCENT, 0.2);
  /** 温度分段色（低/中/高），用于圆环与当前温度数值。 */
  static readonly TEMP_LOW: string = '#2E7D5B';
  static readonly TEMP_MID: string = '#B7791F';
  static readonly TEMP_HIGH: string = '#B3261E';
  static readonly ON_ACCENT: string = '#FFFFFF';
  // 系统语义“确认/成功”色：已连接、完成态；暗色模式自动适配。
  static readonly SUCCESS: ResourceColor = $r('sys.color.confirm');
  static readonly WARNING: string = '#B7791F';
  static readonly WARNING_SOFT: string = alphaColor(AppTheme.WARNING, 0.14);
  static readonly ERROR: string = '#B3261E';
  static readonly ERROR_SOFT: string = alphaColor(AppTheme.ERROR, 0.12);
  /** 赏味期（与温度低段共用同一绿色语义）。 */
  static readonly PEAK: string = '#2E7D5B';
  static readonly PEAK_SOFT: string = alphaColor(AppTheme.PEAK, 0.14);
  /** 养豆期时间条：强调色的浅色段。 */
  static readonly REST_BAR: string = alphaColor(AppTheme.ACCENT, 0.55);

  // —— 材质缺失时的兜底（docs/design.md 3.2）——
  static readonly FALLBACK_BORDER_WIDTH: number = 0.5;
  static readonly FALLBACK_BORDER: string = '#66FFFFFF';
  static readonly FALLBACK_SHADOW: ShadowOptions = {
    radius: 18,
    color: '#24000000',
    offsetY: 6
  };
  static readonly NO_SHADOW: ShadowOptions = {
    radius: 0,
    color: Color.Transparent,
    offsetY: 0
  };
}
