import { AppTheme } from '../common/AppTheme';
import { BeanRules, BeanStage, BeanTimeline } from '../domain/bean';

/**
 * 赏味时间条：养豆 → 最佳赏味 → 风味衰退。
 *
 * 三段宽度按天数比例分配（衰退段固定 30 天，只作为视觉长度），
 * 当前进度用一枚朝上的小三角标在条的对应位置；下方给一句阶段说明。
 * 只接收原始字段，避免把实体对象塞进 @Prop。
 */
@Component
export struct BeanStageBar {
  @Prop roastDate: string = '';
  @Prop restDays: number = BeanRules.DEFAULT_REST_DAYS;
  @Prop peakDays: number = BeanRules.DEFAULT_PEAK_DAYS;
  @Prop opened: boolean = false;
  @Prop refrigerated: boolean = false;
  /** 编辑页预览：条上方显示「养豆 / 赏味期 / 衰退」。 */
  @Prop showSegmentLabels: boolean = false;
  /** 卡片里阶段名已在胶囊上，这里只显示“再养 12 天”。 */
  @Prop showStageName: boolean = false;

  private stage(): number {
    return BeanRules.effectiveStageOfFields(this.roastDate, this.restDays, this.peakDays,
      this.opened, this.refrigerated, new Date());
  }

  private timeline(): BeanTimeline {
    return BeanRules.timelineOfFields(this.roastDate, this.restDays, this.peakDays, new Date());
  }

  private segmentWidth(weight: number): string {
    const total: BeanTimeline = this.timeline();
    const sum: number = total.restWeight + total.peakWeight + total.declineWeight;
    if (sum <= 0) {
      return '33.3%';
    }
    return `${weight * 100 / sum}%`;
  }

  private stageLabel(): Resource {
    if (this.stage() === BeanStage.RESTING) {
      return $r('app.string.beanStageRest');
    }
    if (this.stage() === BeanStage.PEAK) {
      return $r('app.string.beanStagePeak');
    }
    return $r('app.string.beanStageDecline');
  }

  private stageDetail(): Resource {
    const effectiveAge: number = BeanRules.effectiveAgeDaysOfFields(this.roastDate, this.opened,
      this.refrigerated, new Date());
    if (this.stage() === BeanStage.RESTING) {
      return $r('app.string.beanRestRemain',
        Math.max(0, Math.ceil(this.restDays - effectiveAge)));
    }
    if (this.stage() === BeanStage.PEAK) {
      return $r('app.string.beanPeakRemain',
        Math.max(0, Math.ceil(this.restDays + this.peakDays - effectiveAge)));
    }
    return $r('app.string.beanDeclineDays',
      Math.max(0, Math.ceil(effectiveAge - this.restDays - this.peakDays)));
  }

  private stageColor(): ResourceColor {
    if (this.stage() === BeanStage.RESTING) {
      return AppTheme.WARNING;
    }
    if (this.stage() === BeanStage.PEAK) {
      return AppTheme.PEAK;
    }
    return AppTheme.TEXT_TERTIARY;
  }

  private markerLeftWeight(): number {
    return Math.max(0.5, BeanRules.effectiveProgressOfFields(this.roastDate, this.restDays,
      this.peakDays, this.opened, this.refrigerated, new Date()));
  }

  private markerRightWeight(): number {
    return Math.max(0.5, 100 - BeanRules.effectiveProgressOfFields(this.roastDate, this.restDays,
      this.peakDays, this.opened, this.refrigerated, new Date()));
  }

  @Builder
  segmentLabels() {
    Row() {
      Text($r('app.string.beanStageRestShort'))
        .fontSize(AppTheme.FONT_TINY)
        .fontColor(AppTheme.TEXT_TERTIARY)
        .width(this.segmentWidth(this.timeline().restWeight))
      Text($r('app.string.beanStagePeakShort'))
        .fontSize(AppTheme.FONT_TINY)
        .fontColor(AppTheme.TEXT_TERTIARY)
        .width(this.segmentWidth(this.timeline().peakWeight))
        .textAlign(TextAlign.Center)
      Text($r('app.string.beanStageDeclineShort'))
        .fontSize(AppTheme.FONT_TINY)
        .fontColor(AppTheme.TEXT_TERTIARY)
        .width(this.segmentWidth(this.timeline().declineWeight))
        .textAlign(TextAlign.End)
    }
    .width('100%')
  }

  @Builder
  bar() {
    Row() {
      Row()
        .width(this.segmentWidth(this.timeline().restWeight))
        .height(AppTheme.STAGE_BAR_HEIGHT)
        .backgroundColor(AppTheme.REST_BAR)
      Row()
        .width(this.segmentWidth(this.timeline().peakWeight))
        .height(AppTheme.STAGE_BAR_HEIGHT)
        .backgroundColor(AppTheme.PEAK)
      Row()
        .width(this.segmentWidth(this.timeline().declineWeight))
        .height(AppTheme.STAGE_BAR_HEIGHT)
        .backgroundColor(AppTheme.GAUGE_TRACK)
    }
    .width('100%')
    .height(AppTheme.STAGE_BAR_HEIGHT)
    .borderRadius(AppTheme.STAGE_BAR_HEIGHT / 2)
    .clip(true)
  }

  @Builder
  marker() {
    Row() {
      Blank().layoutWeight(this.markerLeftWeight())
      SymbolGlyph($r('sys.symbol.arrowtriangle_up_fill'))
        .fontSize(AppTheme.STAGE_MARKER_SIZE)
        .fontColor([AppTheme.TEXT_SECONDARY])
      Blank().layoutWeight(this.markerRightWeight())
    }
    .width('100%')
    .height(AppTheme.STAGE_MARKER_SIZE)
  }

  build() {
    Column({ space: AppTheme.SPACE_XS }) {
      if (this.showSegmentLabels) {
        this.segmentLabels()
      }
      this.bar()
      this.marker()
      Row({ space: AppTheme.SPACE_XS }) {
        if (this.showStageName) {
          Text(this.stageLabel())
            .fontSize(AppTheme.FONT_CAPTION)
            .fontWeight(AppTheme.WEIGHT_MEDIUM)
            .fontColor(this.stageColor())
          Text('·')
            .fontSize(AppTheme.FONT_CAPTION)
            .fontColor(AppTheme.TEXT_TERTIARY)
        }
        Text(this.stageDetail())
          .fontSize(AppTheme.FONT_CAPTION)
          .fontColor(this.showStageName ? AppTheme.TEXT_SECONDARY : this.stageColor())
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
