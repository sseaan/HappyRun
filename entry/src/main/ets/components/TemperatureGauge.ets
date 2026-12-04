import { AppTheme } from '../common/AppTheme';
import { temperatureColorF } from '../common/TemperatureColors';
import {
  ParamLimits,
  TemperatureUnit,
  displayTemperature
} from '../domain/device-params';

/**
 * 控制页温度圆环（只读指示，配色随温度变化）。
 *
 * - 弧长 = 当前温度 / 上限（默认 100℃），颜色按 绿 <60℃ / 黄 60–85℃ / 红 ≥85℃；
 * - 轨道上的小圆点标记预设温度；
 * - 圆心只放当前温度与状态胶囊，预设温度/剩余时间在卡片下方展示，避免任何叠放错位。
 */
@Component
export struct TemperatureGauge {
  @Prop @Watch('redraw') currentF: number = 0;
  @Prop @Watch('redraw') presetF: number = 0;
  @Prop @Watch('redraw') unit: number = TemperatureUnit.CELSIUS;
  @Prop statusText: Resource = $r('app.string.standby');
  @Prop statusSuccess: boolean = false;
  @Prop showPhase: boolean = false;
  @Prop phaseText: Resource = $r('app.string.phaseHeating');
  @Prop isConnected: boolean = true;

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private context: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private canvasReady: boolean = false;

  redraw(): void {
    if (this.canvasReady) {
      this.draw();
    }
  }

  private unitLabel(): Resource {
    return this.unit === TemperatureUnit.CELSIUS
      ? $r('app.string.unitCelsius')
      : $r('app.string.unitFahrenheit');
  }

  private currentDisplay(): number {
    return displayTemperature(this.currentF, this.unit);
  }

  private presetDisplay(): number {
    return displayTemperature(this.presetF, this.unit);
  }

  private maxDisplay(): number {
    return displayTemperature(ParamLimits.TEMP_MAX_F, this.unit);
  }

  private ratio(value: number): number {
    const max: number = Math.max(1, this.maxDisplay());
    return Math.max(0, Math.min(1, value / max));
  }

  /** 缺口环：从左下 135° 起，顺时针 270°，底部留 90° 缺口。 */
  private startAngle(): number {
    return Math.PI * 0.75;
  }

  private sweepAngle(): number {
    return Math.PI * 1.5;
  }

  private currentColor(): string {
    return temperatureColorF(this.currentF);
  }

  private draw(): void {
    const ctx: CanvasRenderingContext2D = this.context;
    const width: number = ctx.width;
    const height: number = ctx.height;
    const size: number = Math.min(width, height);
    if (size <= 0) {
      return;
    }
    const stroke: number = AppTheme.TEMP_RING_STROKE;
    const radius: number = size / 2 - stroke / 2;
    const cx: number = width / 2;
    const cy: number = height / 2;
    const start: number = this.startAngle();
    const sweep: number = this.sweepAngle();

    ctx.clearRect(0, 0, width, height);
    ctx.lineWidth = stroke;
    ctx.lineCap = 'round';

    ctx.strokeStyle = AppTheme.GAUGE_TRACK_CANVAS;
    ctx.beginPath();
    ctx.arc(cx, cy, radius, start, start + sweep);
    ctx.stroke();

    const currentRatio: number = this.ratio(this.currentDisplay());
    if (currentRatio > 0.002) {
      ctx.strokeStyle = this.currentColor();
      ctx.beginPath();
      ctx.arc(cx, cy, radius, start, start + sweep * currentRatio);
      ctx.stroke();
    }

    // 预设温度标记点
    const presetAngle: number = start + sweep * this.ratio(this.presetDisplay());
    const dotX: number = cx + Math.cos(presetAngle) * radius;
    const dotY: number = cy + Math.sin(presetAngle) * radius;
    ctx.fillStyle = this.currentColor();
    ctx.beginPath();
    ctx.arc(dotX, dotY, AppTheme.GAUGE_DOT_SIZE / 2, 0, Math.PI * 2);
    ctx.fill();
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Canvas(this.context)
        .width('100%')
        .height('100%')
        .onReady(() => {
          this.canvasReady = true;
          this.draw();
        })

      Column({ space: AppTheme.SPACE_SM }) {
        Row({ space: AppTheme.SPACE_XS }) {
          Text(this.currentDisplay().toString())
            .fontSize(AppTheme.FONT_HERO)
            .fontWeight(AppTheme.WEIGHT_BOLD)
            .fontColor(this.currentColor())
          Text(this.unitLabel())
            .fontSize(AppTheme.FONT_CAPTION)
            .fontColor(AppTheme.TEXT_SECONDARY)
            .padding({ bottom: AppTheme.SPACE_MD })
        }
        .alignItems(VerticalAlign.Bottom)

        Text(this.statusText)
          .fontSize(AppTheme.FONT_CAPTION)
          .fontColor(this.statusSuccess ? AppTheme.ON_ACCENT : AppTheme.TEXT_SECONDARY)
          .backgroundColor(this.statusSuccess ? AppTheme.SUCCESS : AppTheme.GAUGE_TRACK)
          .borderRadius(AppTheme.ROW_RADIUS)
          .padding({
            left: AppTheme.SPACE_MD,
            right: AppTheme.SPACE_MD,
            top: AppTheme.SPACE_XS,
            bottom: AppTheme.SPACE_XS
          })

        if (this.showPhase) {
          Text(this.phaseText)
            .fontSize(AppTheme.FONT_TINY)
            .fontColor(AppTheme.ACCENT)
        }
      }
      .alignItems(HorizontalAlign.Center)
      .hitTestBehavior(HitTestMode.None)
    }
    .width('100%')
    .aspectRatio(1)
    .constraintSize({ maxWidth: AppTheme.TEMP_RING_MAX_SIZE })
    .onAreaChange((oldArea: Area, newArea: Area) => {
      this.redraw();
    })
    .opacity(this.isConnected ? 1 : 0.4)
    .accessibilityText($r('app.string.currentTempLabel'))
  }
}
