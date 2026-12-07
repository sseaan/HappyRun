import { AppTheme } from '../common/AppTheme';
import { AppConfig } from '../domain/app-config';

/**
 * 电量圆环（截图逻辑：右上角圆环 + 百分比）。
 * 未连接时降透明；低电量用警示色。设备回包不含充电态，不显示闪电。
 */
@Component
export struct BatteryRing {
  @Prop battery: number = 0;
  @Prop connected: boolean = true;

  private color(): ResourceColor {
    if (this.battery < AppConfig.LOW_BATTERY_PERCENT) {
      return AppTheme.WARNING;
    }
    return AppTheme.SUCCESS;
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Progress({ value: Math.max(0, Math.min(100, this.battery)), total: 100, type: ProgressType.Ring })
        .width(AppTheme.BATTERY_RING_SIZE)
        .height(AppTheme.BATTERY_RING_SIZE)
        .color(this.color())
        .backgroundColor(AppTheme.GAUGE_TRACK)
        .style({ strokeWidth: AppTheme.BATTERY_RING_STROKE })

      Row() {
        Text(Math.round(this.battery).toString())
          .fontSize(AppTheme.FONT_TINY)
          .fontColor(this.color())
        Text($r('app.string.percentUnit'))
          .fontSize(AppTheme.FONT_TINY)
          .fontColor(this.color())
      }
    }
    .width(AppTheme.BATTERY_RING_SIZE)
    .height(AppTheme.BATTERY_RING_SIZE)
    .opacity(this.connected ? 1 : 0.4)
    .accessibilityText($r('app.string.batteryLabel'))
  }
}
