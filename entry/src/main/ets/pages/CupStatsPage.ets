import { HdsNavDestination, HdsNavDestinationTitleMode } from '@kit.UIDesignKit';
import { AppTheme } from '../common/AppTheme';
import { immersiveTitleBar } from '../common/HdsTitleBar';
import { CupBucket, CupStatsVM } from '../viewmodels/CupStatsVM';

const RANGE_WEEK: number = 0;
const RANGE_MONTH: number = 1;
const RANGE_YEAR: number = 2;

/**
 * 健康管理（控制页磁贴进入）：杯数统计。
 *
 * 周 / 月 / 年 三种范围，带周期切换（周、月、年的上一期/下一期，未来不可选）。
 * 计数规则：每完成一次「加热萃取」或「萃取」计 1 杯，「加热」不计。
 */
@Component
export struct CupStatsPage {
  @StorageProp('cupStatsData') @Watch('refresh') cupData: string = '';
  @State private range: number = RANGE_MONTH;
  @State private periodOffset: number = 0;
  @State private buckets: CupBucket[] = [];
  @State private periodTotal: number = 0;
  @State private total: number = 0;
  @State private maxCount: number = 1;
  @State private barWidth: number = AppTheme.STAT_BAR_WIDTH;
  @State private periodLabel: string = '';

  aboutToAppear(): void {
    this.refresh();
  }

  refresh(): void {
    let buckets: CupBucket[];
    let periodLabel: string;
    let barWidth: number = AppTheme.STAT_BAR_WIDTH;
    if (this.range === RANGE_WEEK) {
      buckets = CupStatsVM.bucketsForWeek(this.periodOffset);
      periodLabel = CupStatsVM.weekLabel(this.periodOffset);
    } else if (this.range === RANGE_YEAR) {
      buckets = CupStatsVM.bucketsForYear(this.periodOffset);
      periodLabel = CupStatsVM.yearLabel(this.periodOffset);
    } else {
      buckets = CupStatsVM.bucketsForMonth(this.periodOffset);
      periodLabel = CupStatsVM.monthLabel(this.periodOffset);
      barWidth = AppTheme.SPACE_XS + 2;
    }
    let maxCount: number = 1;
    for (let index = 0; index < buckets.length; index++) {
      const count: number = buckets[index].count;
      if (count > maxCount) {
        maxCount = count;
      }
    }
    const periodTotal: number = CupStatsVM.totalOf(buckets);
    const total: number = CupStatsVM.totalCount();
    this.buckets = buckets;
    this.periodLabel = periodLabel;
    this.barWidth = barWidth;
    this.periodTotal = periodTotal;
    this.maxCount = maxCount;
    this.total = total;
  }

  private selectRange(range: number): void {
    if (this.range === range) {
      return;
    }
    this.range = range;
    this.periodOffset = 0;
    this.refresh();
  }

  private shiftPeriod(delta: number): void {
    const next: number = this.periodOffset + delta;
    if (next > 0) {
      return;
    }
    this.periodOffset = next;
    this.refresh();
  }

  private barHeight(count: number): number {
    if (count <= 0) {
      return AppTheme.SPACE_XS;
    }
    return AppTheme.SPACE_XS + (AppTheme.STAT_BAR_MAX_HEIGHT - AppTheme.SPACE_XS) * count / this.maxCount;
  }

  @Builder
  rangeTab(label: Resource, range: number) {
    Column({ space: AppTheme.SPACE_XS }) {
      Text(label)
        .fontSize(AppTheme.FONT_BODY)
        .fontColor(this.range === range ? AppTheme.ACCENT : AppTheme.TEXT_SECONDARY)
        .fontWeight(this.range === range ? AppTheme.WEIGHT_MEDIUM : AppTheme.WEIGHT_REGULAR)
      Row()
        .width(AppTheme.TAB_INDICATOR_WIDTH)
        .height(AppTheme.TAB_INDICATOR_HEIGHT)
        .borderRadius(AppTheme.TAB_INDICATOR_HEIGHT / 2)
        .backgroundColor(this.range === range ? AppTheme.ACCENT : Color.Transparent)
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Center)
    .onClick(() => {
      this.selectRange(range);
    })
  }

  /** 桶数据在 Builder 内按下标读取：参数化 @Builder 按值传递会冻结快照。 */
  private bucketCount(index: number): number {
    return index < this.buckets.length ? this.buckets[index].count : 0;
  }

  private bucketLabel(index: number): string {
    return index < this.buckets.length ? this.buckets[index].label : '';
  }

  @Builder
  chartBar(index: number) {
    Column({ space: AppTheme.SPACE_XS }) {
      Text(this.bucketCount(index) > 0 ? this.bucketCount(index).toString() : '')
        .fontSize(AppTheme.FONT_TINY)
        .fontColor(AppTheme.TEXT_TERTIARY)
      Column()
        .width(this.barWidth)
        .height(this.barHeight(this.bucketCount(index)))
        .borderRadius(this.barWidth / 2)
        .backgroundColor(this.bucketCount(index) > 0 ? AppTheme.ACCENT : AppTheme.GAUGE_TRACK)
      if (this.range !== RANGE_MONTH && this.bucketLabel(index).length > 0) {
        Text(this.bucketLabel(index))
          .fontSize(AppTheme.FONT_TINY)
          .fontColor(AppTheme.TEXT_TERTIARY)
          .maxLines(1)
      }
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Center)
    .justifyContent(FlexAlign.End)
  }

  build() {
    HdsNavDestination() {
      Scroll() {
        Column({ space: AppTheme.SPACE_MD }) {
          Text($r('app.string.cupStatsNotice'))
            .fontSize(AppTheme.FONT_CAPTION)
            .fontColor(AppTheme.TEXT_TERTIARY)
            .width('100%')

          // 周 / 月 / 年（下划线样式）
          Column() {
            Row() {
              this.rangeTab($r('app.string.rangeWeek'), RANGE_WEEK)
              this.rangeTab($r('app.string.rangeMonth'), RANGE_MONTH)
              this.rangeTab($r('app.string.rangeYear'), RANGE_YEAR)
            }
            .width('100%')
            Divider().color(AppTheme.DIVIDER)
          }
          .width('100%')

          // 周期切换
          Row() {
            SymbolGlyph($r('sys.symbol.chevron_left'))
              .fontSize(AppTheme.ICON_MD)
              .fontColor([AppTheme.TEXT_SECONDARY])
              .padding(AppTheme.SPACE_SM)
              .onClick(() => {
                this.shiftPeriod(-1);
              })
            Row() {
              Text(this.periodLabel)
                .fontSize(AppTheme.FONT_TITLE)
                .fontWeight(AppTheme.WEIGHT_MEDIUM)
                .fontColor(AppTheme.TEXT_PRIMARY)
            }
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
            SymbolGlyph($r('sys.symbol.chevron_right'))
              .fontSize(AppTheme.ICON_MD)
              .fontColor([this.periodOffset < 0 ? AppTheme.TEXT_SECONDARY : AppTheme.TEXT_TERTIARY])
              .opacity(this.periodOffset < 0 ? 1 : 0.4)
              .padding(AppTheme.SPACE_SM)
              .enabled(this.periodOffset < 0)
              .onClick(() => {
                this.shiftPeriod(1);
              })
          }
          .width('100%')

          // 总杯数
          Column({ space: AppTheme.SPACE_XS }) {
            Text($r('app.string.cupTotalTitle'))
              .fontSize(AppTheme.FONT_CAPTION)
              .fontColor(AppTheme.TEXT_SECONDARY)
            Row({ space: AppTheme.SPACE_XS }) {
              Text(this.periodTotal.toString())
                .fontSize(AppTheme.FONT_HERO)
                .fontWeight(AppTheme.WEIGHT_BOLD)
                .fontColor(AppTheme.TEXT_PRIMARY)
              Text($r('app.string.cupUnit'))
                .fontSize(AppTheme.FONT_CAPTION)
                .fontColor(AppTheme.TEXT_TERTIARY)
                .padding({ bottom: AppTheme.SPACE_SM })
            }
            .alignItems(VerticalAlign.Bottom)
            Row({ space: AppTheme.SPACE_XS }) {
              Text($r('app.string.cupStatsTotal'))
                .fontSize(AppTheme.FONT_TINY)
                .fontColor(AppTheme.TEXT_TERTIARY)
              Text(this.total.toString())
                .fontSize(AppTheme.FONT_TINY)
                .fontColor(AppTheme.TEXT_TERTIARY)
              Text($r('app.string.cupUnit'))
                .fontSize(AppTheme.FONT_TINY)
                .fontColor(AppTheme.TEXT_TERTIARY)
            }
          }
          .width('100%')
          .padding(AppTheme.CARD_PADDING)
          .backgroundColor(AppTheme.CARD_BG)
          .borderRadius(AppTheme.CARD_RADIUS)
          .alignItems(HorizontalAlign.Center)

          // 柱状图
          Column({ space: AppTheme.SPACE_MD }) {
            Row({ space: AppTheme.SPACE_XS }) {
              ForEach(this.buckets, (bucket: CupBucket, index: number) => {
                this.chartBar(index)
              }, (bucket: CupBucket, index: number) => `${this.range}-${this.periodOffset}-${index}`)
            }
            .width('100%')
            .height(AppTheme.STAT_BAR_MAX_HEIGHT + AppTheme.SPACE_XL)
            .alignItems(VerticalAlign.Bottom)

            // 月视图的日期轴（列太窄，标签单独一行）
            if (this.range === RANGE_MONTH && this.buckets.length > 26) {
              Row() {
                Text(this.buckets[0].label)
                  .fontSize(AppTheme.FONT_TINY)
                  .fontColor(AppTheme.TEXT_TERTIARY)
                Blank()
                Text(this.buckets[5].label)
                  .fontSize(AppTheme.FONT_TINY)
                  .fontColor(AppTheme.TEXT_TERTIARY)
                Blank()
                Text(this.buckets[10].label)
                  .fontSize(AppTheme.FONT_TINY)
                  .fontColor(AppTheme.TEXT_TERTIARY)
                Blank()
                Text(this.buckets[15].label)
                  .fontSize(AppTheme.FONT_TINY)
                  .fontColor(AppTheme.TEXT_TERTIARY)
                Blank()
                Text(this.buckets[20].label)
                  .fontSize(AppTheme.FONT_TINY)
                  .fontColor(AppTheme.TEXT_TERTIARY)
                Blank()
                Text(this.buckets[25].label)
                  .fontSize(AppTheme.FONT_TINY)
                  .fontColor(AppTheme.TEXT_TERTIARY)
                Blank()
                Text(this.buckets[this.buckets.length - 1].label)
                  .fontSize(AppTheme.FONT_TINY)
                  .fontColor(AppTheme.TEXT_TERTIARY)
              }
              .width('100%')
            }
          }
          .width('100%')
          .padding(AppTheme.CARD_PADDING)
          .backgroundColor(AppTheme.CARD_BG)
          .borderRadius(AppTheme.CARD_RADIUS)
          .alignItems(HorizontalAlign.Start)

          Text($r('app.string.cupStatsRule'))
            .fontSize(AppTheme.FONT_CAPTION)
            .fontColor(AppTheme.TEXT_TERTIARY)
            .width('100%')
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({
          left: AppTheme.PAGE_PADDING,
          right: AppTheme.PAGE_PADDING,
          top: AppTheme.TITLE_BAR_CONTENT_INSET,
          bottom: AppTheme.CONTENT_BOTTOM_INSET
        })
      }
      .width('100%')
      .height('100%')
      .scrollBar(BarState.Off)
      .align(Alignment.TopStart)
      .backgroundColor(AppTheme.BG)
    }
    .titleBar(immersiveTitleBar($r('app.string.healthTitle')))
    .titleMode(HdsNavDestinationTitleMode.MINI)
    .systemTransition(NavigationSystemTransitionType.SLIDE_RIGHT)
    .backgroundColor(AppTheme.BG)
  }
}
