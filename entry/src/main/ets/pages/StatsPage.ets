import { AppTheme } from '../common/AppTheme';
import { BeanRules } from '../domain/bean';
import { CoffeeCategory, CoffeeLimits, CoffeeLog, CoffeeLogRules, DrinkTemperature, IntakeTotals, VolumeUnit } from '../domain/coffee-log';
import { CoffeeLogVM } from '../viewmodels/CoffeeLogVM';

/**
 * 记录根页（咖啡摄入日历）。
 *
 * 月历 + 咖啡记录 + 当日摄入卡：咖啡因 / 糖 / 热量来自用户手动记录的
 * `CoffeeLog`（加号里的「记录一杯咖啡」），不做自动估算。
 * 旧的杯数统计已移回控制页的「健康管理」。
 */
@Component
export struct StatsPage {
  @StorageProp('coffeeLogRevision') @Watch('onLogsChanged') logRevision: number = 0;
  @StorageProp('safeAreaTopPx') safeAreaTopPx: number = 0;
  @StorageProp('safeAreaBottomPx') safeAreaBottomPx: number = 0;
  @State private monthOffset: number = 0;
  @State private selectedDate: string = '';
  @State private recentOnly: boolean = false;
  @State private records: CoffeeLog[] = [];
  @State private totals: IntakeTotals = new IntakeTotals(0, 0, 0, 0);
  @State private cardDate: string = '';
  @State private caffeineLimit: number = CoffeeLimits.CAFFEINE_MG;
  /** 日志增删后翻转，强制重建页面内容，避免同 key 子树复用旧值。 */
  @State private pageEpoch: boolean = false;
  @State private detailVisible: boolean = false;
  @State private detailLog: CoffeeLog = new CoffeeLog('', '', '', '', 0, 0, 0, 0, '', '', -1, 0, 0, 0, 0, 0, '', false);

  aboutToAppear(): void {
    if (this.selectedDate.length === 0) {
      this.selectedDate = CoffeeLogVM.today();
    }
    this.syncState();
  }

  onLogsChanged(): void {
    this.syncState();
    this.pageEpoch = !this.pageEpoch;
  }

  private syncState(): void {
    const today: string = CoffeeLogVM.today();
    this.cardDate = this.recentOnly ? today : this.selectedDate;
    this.totals = CoffeeLogVM.totalForDate(this.cardDate);
    this.records = this.recentOnly
      ? CoffeeLogVM.between(CoffeeLogVM.recentStart(7), today)
      : CoffeeLogVM.forDate(this.selectedDate);
  }

  private topInset(): number {
    if (this.safeAreaTopPx <= 0) {
      return AppTheme.PAGE_PADDING;
    }
    return this.getUIContext().px2vp(this.safeAreaTopPx) + AppTheme.PAGE_PADDING;
  }

  private monthFirst(): Date {
    const now: Date = new Date();
    return new Date(now.getFullYear(), now.getMonth() + this.monthOffset, 1);
  }

  private monthNumber(): number {
    return this.monthFirst().getMonth() + 1;
  }

  private monthYear(): number {
    return this.monthFirst().getFullYear();
  }

  private monthDays(): number {
    const first: Date = this.monthFirst();
    return new Date(first.getFullYear(), first.getMonth() + 1, 0).getDate();
  }

  private monthRows(): number {
    return Math.ceil((this.monthFirst().getDay() + this.monthDays()) / 7);
  }

  private calendarHeight(): number {
    const rows: number = this.monthRows();
    return rows * AppTheme.CALENDAR_CELL_HEIGHT + (rows - 1) * AppTheme.SPACE_SM;
  }

  /** 前置空格 + 本月日期 + 尾部空格（0 表示空格）。 */
  private calendarCells(): number[] {
    const leading: number = this.monthFirst().getDay();
    const days: number = this.monthDays();
    const total: number = this.monthRows() * 7;
    const cells: number[] = [];
    for (let index = 0; index < total; index++) {
      if (index < leading || index >= leading + days) {
        cells.push(0);
      } else {
        cells.push(index - leading + 1);
      }
    }
    return cells;
  }

  private dayKey(day: number): string {
    const first: Date = this.monthFirst();
    return BeanRules.makeDateKey(first.getFullYear(), first.getMonth() + 1, day);
  }

  private shiftMonth(delta: number): void {
    this.monthOffset += delta;
    if (!this.recentOnly) {
      const first: Date = this.monthFirst();
      this.selectedDate = BeanRules.makeDateKey(first.getFullYear(), first.getMonth() + 1, 1);
    }
    this.syncState();
  }

  private goToday(): void {
    this.monthOffset = 0;
    this.selectedDate = CoffeeLogVM.today();
    this.recentOnly = false;
    this.syncState();
  }

  private toggleRecent(): void {
    this.recentOnly = !this.recentOnly;
    if (this.recentOnly) {
      this.monthOffset = 0;
      this.selectedDate = CoffeeLogVM.today();
    }
    this.syncState();
  }

  private selectDay(day: number): void {
    this.selectedDate = this.dayKey(day);
    this.recentOnly = false;
    this.syncState();
  }

  private inRecentRange(key: string): boolean {
    return this.recentOnly && key >= CoffeeLogVM.recentStart(7) && key <= CoffeeLogVM.today();
  }

  private cardTitle(): Resource {
    return this.cardDate === CoffeeLogVM.today()
      ? $r('app.string.statsIntakeToday')
      : $r('app.string.statsIntakeDay');
  }

  private rangeText(): Resource {
    return this.recentOnly
      ? $r('app.string.statsRangeRecent', this.monthNumber())
      : $r('app.string.statsRangeFull', this.monthNumber());
  }

  private recordStatus(): Resource {
    return this.totals.count > 0
      ? $r('app.string.statsRecordCount', this.totals.count)
      : $r('app.string.statsNoRecords');
  }

  private formatNumber(value: number): string {
    return Number.isInteger(value) ? value.toString() : value.toFixed(1);
  }

  private percentOf(value: number, limit: number): number {
    return CoffeeLogVM.percent(value, limit);
  }

  private limitMenu(): MenuElement[] {
    const items: MenuElement[] = [];
    for (let index = 0; index < CoffeeLimits.CAFFEINE_OPTIONS.length; index++) {
      const option: number = CoffeeLimits.CAFFEINE_OPTIONS[index];
      items.push({
        value: `${option} mg`,
        action: () => {
          this.caffeineLimit = option;
        }
      });
    }
    return items;
  }

  private toast(message: Resource): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message });
    } catch (error) {
      // Toast 属于可选反馈。
    }
  }

  private confirmDelete(log: CoffeeLog): void {
    this.getUIContext().showAlertDialog({
      title: $r('app.string.statsDeleteTip'),
      message: log.beanName.length > 0 ? log.beanName : $r('app.string.statsLogNoBean'),
      autoCancel: true,
      primaryButton: {
        value: $r('app.string.cancelTitle'),
        action: () => {
        }
      },
      secondaryButton: {
        value: $r('app.string.deleteTitle'),
        fontColor: AppTheme.ERROR,
        action: () => {
          if (CoffeeLogVM.remove(log.id)) {
            this.toast($r('app.string.statsDeleted'));
            this.detailVisible = false;
          }
        }
      }
    });
  }

  private recordSummary(log: CoffeeLog): string {
    if (log.volumeMl > 0) {
      const volume: number = CoffeeLogRules.toDisplayVolume(log.volumeMl, log.volumeUnit);
      const unit: string = log.volumeUnit === VolumeUnit.OZ ? 'oz' : 'ml';
      return `${this.formatNumber(volume)}${unit} · ${this.formatNumber(log.caffeineMg)}mg · ` +
        `${this.formatNumber(log.sugarG)}g · ${this.formatNumber(log.caloriesKcal)}kcal`;
    }
    return `${this.formatNumber(log.doseGrams)}g · ${this.formatNumber(log.caffeineMg)}mg · ` +
      `${this.formatNumber(log.sugarG)}g · ${this.formatNumber(log.caloriesKcal)}kcal`;
  }

  private recordDateText(log: CoffeeLog): string {
    const parts: number[] = BeanRules.dateParts(log.date);
    const date: string = `${parts[1]}/${parts[2]}`;
    return log.time.length > 0 ? `${date} ${log.time}` : date;
  }

  private categoryLabel(category: number): Resource {
    if (category === CoffeeCategory.AMERICANO) {
      return $r('app.string.coffeeCategoryAmericano');
    }
    if (category === CoffeeCategory.COCONUT_LATTE) {
      return $r('app.string.coffeeCategoryCoconutLatte');
    }
    if (category === CoffeeCategory.FLAT_WHITE) {
      return $r('app.string.coffeeCategoryFlatWhite');
    }
    if (category === CoffeeCategory.POUR_OVER) {
      return $r('app.string.coffeeCategoryPourOver');
    }
    if (category === CoffeeCategory.DIRTY) {
      return $r('app.string.coffeeCategoryDirty');
    }
    if (category === CoffeeCategory.COLD_BREW) {
      return $r('app.string.coffeeCategoryColdBrew');
    }
    if (category === CoffeeCategory.SUPER_EXTRACTION) {
      return $r('app.string.coffeeCategorySuperExtraction');
    }
    return $r('app.string.coffeeCategoryLatte');
  }

  @Builder
  pageHeader() {
    Row({ space: AppTheme.SPACE_SM }) {
      Column({ space: 0 }) {
        Text($r('app.string.statsMonthNumber', this.monthNumber()))
          .fontSize(AppTheme.FONT_HERO)
          .fontWeight(AppTheme.WEIGHT_BOLD)
          .fontColor(AppTheme.TEXT_PRIMARY)
        Text($r('app.string.statsYearLabel', this.monthYear()))
          .fontSize(AppTheme.FONT_CAPTION)
          .fontColor(AppTheme.TEXT_TERTIARY)
      }
      .alignItems(HorizontalAlign.Start)

      Blank()

      Row({ space: AppTheme.SPACE_XS }) {
        Row({ space: AppTheme.SPACE_XS }) {
          SymbolGlyph($r('sys.symbol.calendar'))
            .fontSize(AppTheme.ICON_SM)
            .fontColor([this.recentOnly ? AppTheme.ACCENT : AppTheme.TEXT_SECONDARY])
          Text(this.recentOnly
            ? $r('app.string.statsRecent7')
            : $r('app.string.statsFullMonth'))
            .fontSize(AppTheme.FONT_CAPTION)
            .fontColor(this.recentOnly ? AppTheme.ACCENT : AppTheme.TEXT_SECONDARY)
        }
        .height(36)
        .padding({ left: AppTheme.SPACE_MD, right: AppTheme.SPACE_MD })
        .backgroundColor(this.recentOnly ? AppTheme.ACCENT_SOFT : AppTheme.CARD_BG)
        .borderRadius(18)
        .onClick(() => {
          this.toggleRecent();
        })

        SymbolGlyph($r('sys.symbol.chevron_left'))
          .fontSize(AppTheme.ICON_MD)
          .fontColor([AppTheme.TEXT_SECONDARY])
          .padding(AppTheme.SPACE_XS)
          .onClick(() => {
            this.shiftMonth(-1);
          })
        Text($r('app.string.statsMonthNumber', this.monthNumber()))
          .fontSize(AppTheme.FONT_TITLE)
          .fontWeight(AppTheme.WEIGHT_MEDIUM)
          .fontColor(AppTheme.TEXT_PRIMARY)
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(AppTheme.ICON_MD)
          .fontColor([AppTheme.TEXT_SECONDARY])
          .padding(AppTheme.SPACE_XS)
          .onClick(() => {
            this.shiftMonth(1);
          })
      }
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  weekHeader() {
    Row() {
      Text($r('app.string.weekSunday'))
        .fontSize(AppTheme.FONT_CAPTION)
        .fontColor(AppTheme.TEXT_TERTIARY)
        .layoutWeight(1)
        .textAlign(TextAlign.Center)
      Text($r('app.string.weekMonday'))
        .fontSize(AppTheme.FONT_CAPTION)
        .fontColor(AppTheme.TEXT_TERTIARY)
        .layoutWeight(1)
        .textAlign(TextAlign.Center)
      Text($r('app.string.weekTuesday'))
        .fontSize(AppTheme.FONT_CAPTION)
        .fontColor(AppTheme.TEXT_TERTIARY)
        .layoutWeight(1)
        .textAlign(TextAlign.Center)
      Text($r('app.string.weekWednesday'))
        .fontSize(AppTheme.FONT_CAPTION)
        .fontColor(AppTheme.TEXT_TERTIARY)
        .layoutWeight(1)
        .textAlign(TextAlign.Center)
      Text($r('app.string.weekThursday'))
        .fontSize(AppTheme.FONT_CAPTION)
        .fontColor(AppTheme.TEXT_TERTIARY)
        .layoutWeight(1)
        .textAlign(TextAlign.Center)
      Text($r('app.string.weekFriday'))
        .fontSize(AppTheme.FONT_CAPTION)
        .fontColor(AppTheme.TEXT_TERTIARY)
        .layoutWeight(1)
        .textAlign(TextAlign.Center)
      Text($r('app.string.weekSaturday'))
        .fontSize(AppTheme.FONT_CAPTION)
        .fontColor(AppTheme.TEXT_TERTIARY)
        .layoutWeight(1)
        .textAlign(TextAlign.Center)
    }
    .width('100%')
  }

  @Builder
  dayCell(day: number) {
    Stack({ alignContent: Alignment.Center }) {
      Column({ space: 1 }) {
        Text(day.toString())
          .fontSize(AppTheme.FONT_BODY)
          .fontWeight(this.selectedDate === this.dayKey(day) ? AppTheme.WEIGHT_MEDIUM : AppTheme.WEIGHT_REGULAR)
          .fontColor(this.selectedDate === this.dayKey(day) ? AppTheme.ON_ACCENT :
            (this.dayKey(day) === CoffeeLogVM.today() ? AppTheme.ACCENT : AppTheme.TEXT_PRIMARY))
        if (CoffeeLogVM.hasLog(this.dayKey(day))) {
          Row()
            .width(4)
            .height(4)
            .borderRadius(2)
            .backgroundColor(this.selectedDate === this.dayKey(day) ? AppTheme.ON_ACCENT : AppTheme.ACCENT)
        }
      }
      .alignItems(HorizontalAlign.Center)
    }
    .width('100%')
    .height(AppTheme.CALENDAR_CELL_HEIGHT)
    .borderRadius(AppTheme.SPACE_MD)
    .backgroundColor(this.selectedDate === this.dayKey(day) ? AppTheme.ACCENT :
      (this.inRecentRange(this.dayKey(day)) ? AppTheme.ACCENT_SOFT : AppTheme.GAUGE_TRACK))
    .onClick(() => {
      this.selectDay(day);
    })
  }

  @Builder
  calendarCard() {
    Column({ space: AppTheme.SPACE_MD }) {
      this.weekHeader()
      Grid() {
        ForEach(this.calendarCells(), (cell: number, index: number) => {
          GridItem() {
            if (cell > 0) {
              this.dayCell(cell)
            }
          }
        }, (cell: number, index: number) => `${this.monthYear()}-${this.monthNumber()}-${index}`)
      }
      .columnsTemplate('1fr 1fr 1fr 1fr 1fr 1fr 1fr')
      .columnsGap(AppTheme.SPACE_SM)
      .rowsGap(AppTheme.SPACE_SM)
      .width('100%')
      .height(this.calendarHeight())
    }
    .width('100%')
    .padding(AppTheme.CARD_PADDING)
    .backgroundColor(AppTheme.CARD_BG)
    .borderRadius(AppTheme.CARD_RADIUS)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  intakeRow(label: Resource, value: string, ratio: number) {
    Column({ space: AppTheme.SPACE_XS }) {
      Row() {
        Text(label)
          .fontSize(AppTheme.FONT_CAPTION)
          .fontColor(AppTheme.TEXT_SECONDARY)
        Blank()
        Text(value)
          .fontSize(AppTheme.FONT_TINY)
          .fontColor(AppTheme.TEXT_TERTIARY)
      }
      .width('100%')

      Stack({ alignContent: Alignment.Start }) {
        Row()
          .width('100%')
          .height(AppTheme.SPACE_XS)
          .borderRadius(AppTheme.SPACE_XS / 2)
          .backgroundColor(AppTheme.GAUGE_TRACK)
        Row()
          .width(`${Math.min(100, Math.max(0, ratio * 100))}%`)
          .height(AppTheme.SPACE_XS)
          .borderRadius(AppTheme.SPACE_XS / 2)
          .backgroundColor(AppTheme.ACCENT)
      }
      .width('100%')
      .height(AppTheme.SPACE_XS)
    }
    .width('100%')
  }

  @Builder
  intakeCard() {
    Column({ space: AppTheme.SPACE_MD }) {
      Row({ space: AppTheme.SPACE_MD }) {
        Stack() {
          SymbolGlyph($r('sys.symbol.bolt_fill'))
            .fontSize(AppTheme.ICON_MD)
            .fontColor([AppTheme.ACCENT])
        }
        .width(AppTheme.BEAN_THUMB_SIZE)
        .height(AppTheme.BEAN_THUMB_SIZE)
        .borderRadius(AppTheme.ROW_RADIUS)
        .backgroundColor(AppTheme.ACCENT_SOFT)

        Column({ space: 2 }) {
          Text(this.cardTitle())
            .fontSize(AppTheme.FONT_TITLE)
            .fontWeight(AppTheme.WEIGHT_MEDIUM)
            .fontColor(AppTheme.TEXT_PRIMARY)
          Row({ space: AppTheme.SPACE_XS }) {
            Text(this.formatNumber(this.totals.caffeineMg))
              .fontSize(AppTheme.FONT_HEADING)
              .fontWeight(AppTheme.WEIGHT_BOLD)
              .fontColor(AppTheme.TEXT_PRIMARY)
            Text($r('app.string.statsMgUnit'))
              .fontSize(AppTheme.FONT_CAPTION)
              .fontColor(AppTheme.TEXT_SECONDARY)
            Text('·')
              .fontSize(AppTheme.FONT_CAPTION)
              .fontColor(AppTheme.TEXT_TERTIARY)
            Text(`${this.percentOf(this.totals.caffeineMg, this.caffeineLimit)}%`)
              .fontSize(AppTheme.FONT_CAPTION)
              .fontColor(AppTheme.TEXT_SECONDARY)
            Text('·')
              .fontSize(AppTheme.FONT_CAPTION)
              .fontColor(AppTheme.TEXT_TERTIARY)
            Text(this.recordStatus())
              .fontSize(AppTheme.FONT_CAPTION)
              .fontColor(AppTheme.TEXT_TERTIARY)
              .maxLines(1)
          }
          .alignItems(VerticalAlign.Bottom)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Row({ space: 2 }) {
          Text($r('app.string.statsLimit', this.caffeineLimit))
            .fontSize(AppTheme.FONT_TINY)
            .fontColor(AppTheme.TEXT_SECONDARY)
          SymbolGlyph($r('sys.symbol.chevron_down'))
            .fontSize(AppTheme.FONT_TINY)
            .fontColor([AppTheme.TEXT_TERTIARY])
        }
        .height(30)
        .padding({ left: AppTheme.SPACE_SM, right: AppTheme.SPACE_SM })
        .backgroundColor(AppTheme.GAUGE_TRACK)
        .borderRadius(15)
        .bindMenu(this.limitMenu())
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      this.intakeRow($r('app.string.statsCaffeine'),
        `${this.formatNumber(this.totals.caffeineMg)} mg / ${this.caffeineLimit} mg`,
        this.percentOf(this.totals.caffeineMg, this.caffeineLimit) / 100)
      this.intakeRow($r('app.string.statsSugar'),
        `${this.formatNumber(this.totals.sugarG)} g / ${CoffeeLimits.SUGAR_G} g`,
        this.totals.sugarG / CoffeeLimits.SUGAR_G)
      this.intakeRow($r('app.string.statsCalories'),
        `${this.formatNumber(this.totals.caloriesKcal)} kcal / ${CoffeeLimits.CALORIES_KCAL} kcal`,
        this.totals.caloriesKcal / CoffeeLimits.CALORIES_KCAL)
    }
    .width('100%')
    .padding(AppTheme.CARD_PADDING)
    .backgroundColor(AppTheme.CARD_BG)
    .borderRadius(AppTheme.CARD_RADIUS)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  recordsHeader() {
    Row({ space: AppTheme.SPACE_SM }) {
      Text($r('app.string.statsRecordsTitle'))
        .fontSize(AppTheme.FONT_HEADING)
        .fontWeight(AppTheme.WEIGHT_BOLD)
        .fontColor(AppTheme.TEXT_PRIMARY)
      Text(this.rangeText())
        .fontSize(AppTheme.FONT_TINY)
        .fontColor(AppTheme.TEXT_TERTIARY)
        .padding({ left: AppTheme.SPACE_SM, right: AppTheme.SPACE_SM, top: 2, bottom: 2 })
        .backgroundColor(AppTheme.GAUGE_TRACK)
        .borderRadius(AppTheme.SPACE_SM)
      Blank()
      Row({ space: AppTheme.SPACE_XS }) {
        SymbolGlyph($r('sys.symbol.calendar'))
          .fontSize(AppTheme.ICON_SM)
          .fontColor([AppTheme.TEXT_SECONDARY])
        Text($r('app.string.statsToday'))
          .fontSize(AppTheme.FONT_CAPTION)
          .fontColor(AppTheme.TEXT_SECONDARY)
      }
      .height(36)
      .padding({ left: AppTheme.SPACE_MD, right: AppTheme.SPACE_MD })
      .backgroundColor(AppTheme.CARD_BG)
      .borderRadius(18)
      .onClick(() => {
        this.goToday();
      })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  logRow(log: CoffeeLog) {
    Row({ space: AppTheme.SPACE_MD }) {
      Stack() {
        SymbolGlyph($r('sys.symbol.cup_fill'))
          .fontSize(AppTheme.ICON_MD)
          .fontColor([AppTheme.ACCENT])
      }
      .width(AppTheme.BEAN_THUMB_SIZE)
      .height(AppTheme.BEAN_THUMB_SIZE)
      .borderRadius(AppTheme.ROW_RADIUS)
      .backgroundColor(AppTheme.ACCENT_SOFT)

      Column({ space: 2 }) {
        Row({ space: AppTheme.SPACE_SM }) {
          Text(log.drinkName.length > 0 ? log.drinkName :
            (log.beanName.length > 0 ? log.beanName : $r('app.string.coffeeDefaultName')))
            .fontSize(AppTheme.FONT_TITLE)
            .fontWeight(AppTheme.WEIGHT_MEDIUM)
            .fontColor(AppTheme.TEXT_PRIMARY)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (this.recentOnly) {
            Text(this.recordDateText(log))
              .fontSize(AppTheme.FONT_TINY)
              .fontColor(AppTheme.TEXT_TERTIARY)
          } else if (log.time.length > 0) {
            Text(log.time)
              .fontSize(AppTheme.FONT_TINY)
              .fontColor(AppTheme.TEXT_TERTIARY)
          }
        }
        .width('100%')

        Row({ space: AppTheme.SPACE_XS }) {
          if (log.category >= 0) {
            Text(this.categoryLabel(log.category))
              .fontSize(AppTheme.FONT_TINY)
              .fontColor(AppTheme.TEXT_SECONDARY)
              .padding({ left: AppTheme.SPACE_SM, right: AppTheme.SPACE_SM, top: 1, bottom: 1 })
              .backgroundColor(AppTheme.GAUGE_TRACK)
              .borderRadius(AppTheme.SPACE_SM)
          }
          Text(this.recordSummary(log))
            .fontSize(AppTheme.FONT_TINY)
            .fontColor(AppTheme.TEXT_TERTIARY)
            .maxLines(1)
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(AppTheme.ICON_SM)
        .fontColor([AppTheme.TEXT_TERTIARY])
    }
    .width('100%')
    .padding(AppTheme.CARD_PADDING)
    .backgroundColor(AppTheme.CARD_BG)
    .borderRadius(AppTheme.CARD_RADIUS)
    .accessibilityText($r('app.string.recordDetailTitle'))
    .onClick(() => {
      this.detailLog = log;
      this.detailVisible = true;
    })
  }

  @Builder
  emptyRecords() {
    Column({ space: AppTheme.SPACE_XS }) {
      Text($r('app.string.statsNoRecords'))
        .fontSize(AppTheme.FONT_BODY)
        .fontColor(AppTheme.TEXT_SECONDARY)
      Text($r('app.string.statsEmptyHint'))
        .fontSize(AppTheme.FONT_TINY)
        .fontColor(AppTheme.TEXT_TERTIARY)
        .textAlign(TextAlign.Center)
    }
    .width('100%')
    .padding(AppTheme.SPACE_XL)
    .backgroundColor(AppTheme.CARD_BG)
    .borderRadius(AppTheme.CARD_RADIUS)
    .alignItems(HorizontalAlign.Center)
  }

  private bottomInset(): number {
    return this.safeAreaBottomPx > 0
      ? this.getUIContext().px2vp(this.safeAreaBottomPx)
      : 0;
  }

  private detailTitle(): ResourceStr {
    const log: CoffeeLog = this.detailLog;
    if (log.drinkName.length > 0) {
      return log.drinkName;
    }
    if (log.beanName.length > 0) {
      return log.beanName;
    }
    return $r('app.string.coffeeDefaultName');
  }

  private detailVolume(): string {
    const log: CoffeeLog = this.detailLog;
    if (log.volumeMl <= 0) {
      return '';
    }
    const value: number = CoffeeLogRules.toDisplayVolume(log.volumeMl, log.volumeUnit);
    const unit: string = log.volumeUnit === VolumeUnit.OZ ? 'oz' : 'ml';
    return `${this.formatNumber(value)}${unit}`;
  }

  @Builder
  detailHandle() {
    Row() {
      Row()
        .width(AppTheme.SHEET_HANDLE_WIDTH)
        .height(AppTheme.SHEET_HANDLE_HEIGHT)
        .borderRadius(AppTheme.SHEET_HANDLE_HEIGHT / 2)
        .backgroundColor(AppTheme.GAUGE_TRACK)
    }
    .width('100%')
    .height(AppTheme.SPACE_XL)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  detailStat(label: Resource, value: string, unit: string) {
    Column({ space: AppTheme.SPACE_XS }) {
      Text(label)
        .fontSize(AppTheme.FONT_TINY)
        .fontColor(AppTheme.TEXT_TERTIARY)
      Row({ space: 2 }) {
        Text(value)
          .fontSize(AppTheme.FONT_TITLE)
          .fontWeight(AppTheme.WEIGHT_MEDIUM)
          .fontColor(AppTheme.TEXT_PRIMARY)
        Text(unit)
          .fontSize(AppTheme.FONT_TINY)
          .fontColor(AppTheme.TEXT_TERTIARY)
          .padding({ bottom: 2 })
      }
      .alignItems(VerticalAlign.Bottom)
    }
    .layoutWeight(1)
    .padding(AppTheme.SPACE_MD)
    .backgroundColor(AppTheme.GAUGE_TRACK)
    .borderRadius(AppTheme.ROW_RADIUS)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  detailInfoRow(label: Resource, value: string) {
    Row({ space: AppTheme.SPACE_MD }) {
      Text(label)
        .fontSize(AppTheme.FONT_CAPTION)
        .fontColor(AppTheme.TEXT_SECONDARY)
        .layoutWeight(1)
      Text(value)
        .fontSize(AppTheme.FONT_BODY)
        .fontColor(AppTheme.TEXT_PRIMARY)
        .textAlign(TextAlign.End)
        .maxLines(2)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  detailRating() {
    Row({ space: AppTheme.SPACE_SM }) {
      Text($r('app.string.recordDetailRating'))
        .fontSize(AppTheme.FONT_CAPTION)
        .fontColor(AppTheme.TEXT_SECONDARY)
        .layoutWeight(1)
      ForEach([1, 2, 3, 4, 5], (value: number) => {
        SymbolGlyph(value <= this.detailLog.rating ? $r('sys.symbol.heart_fill') : $r('sys.symbol.heart'))
          .fontSize(AppTheme.ICON_SM)
          .fontColor([value <= this.detailLog.rating ? AppTheme.ACCENT : AppTheme.TEXT_TERTIARY])
      }, (value: number) => `detail-rating-${value}`)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  recordDetailSheet() {
    Stack({ alignContent: Alignment.Bottom }) {
      Row()
        .width('100%')
        .height('100%')
        .backgroundColor(AppTheme.SCRIM)
        .onClick(() => {
          this.detailVisible = false;
        })

      Column() {
        this.detailHandle()
        Row({ space: AppTheme.SPACE_SM }) {
          Text($r('app.string.recordDetailTitle'))
            .fontSize(AppTheme.FONT_TITLE)
            .fontWeight(AppTheme.WEIGHT_MEDIUM)
            .fontColor(AppTheme.TEXT_PRIMARY)
            .layoutWeight(1)
          Stack() {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(AppTheme.ICON_MD)
              .fontColor([AppTheme.TEXT_SECONDARY])
          }
          .width(AppTheme.MIN_TOUCH)
          .height(AppTheme.MIN_TOUCH)
          .borderRadius(AppTheme.MIN_TOUCH / 2)
          .backgroundColor(AppTheme.GAUGE_TRACK)
          .onClick(() => {
            this.detailVisible = false;
          })
        }
        .width('100%')
        .padding({ left: AppTheme.PAGE_PADDING, right: AppTheme.PAGE_PADDING })

        Scroll() {
          Column({ space: AppTheme.SPACE_MD }) {
            Text(this.detailTitle())
              .fontSize(AppTheme.FONT_HEADING)
              .fontWeight(AppTheme.WEIGHT_BOLD)
              .fontColor(AppTheme.TEXT_PRIMARY)
              .width('100%')
              .maxLines(2)

            Flex({ wrap: FlexWrap.Wrap }) {
              Row({ space: AppTheme.SPACE_XS }) {
                Text($r('app.string.dateMonthDay', BeanRules.dateParts(this.detailLog.date)[1],
                  BeanRules.dateParts(this.detailLog.date)[2]))
                  .fontSize(AppTheme.FONT_CAPTION)
                  .fontColor(AppTheme.TEXT_TERTIARY)
                if (this.detailLog.time.length > 0) {
                  Text(this.detailLog.time)
                    .fontSize(AppTheme.FONT_CAPTION)
                    .fontColor(AppTheme.TEXT_TERTIARY)
                }
              }
              .margin({ right: AppTheme.SPACE_SM, bottom: AppTheme.SPACE_XS })

              if (this.detailLog.category >= 0) {
                Text(this.categoryLabel(this.detailLog.category))
                  .fontSize(AppTheme.FONT_TINY)
                  .fontColor(AppTheme.TEXT_SECONDARY)
                  .padding({ left: AppTheme.SPACE_SM, right: AppTheme.SPACE_SM, top: 2, bottom: 2 })
                  .backgroundColor(AppTheme.GAUGE_TRACK)
                  .borderRadius(AppTheme.SPACE_SM)
                  .margin({ right: AppTheme.SPACE_SM, bottom: AppTheme.SPACE_XS })
              }
              if (this.detailVolume().length > 0) {
                Text(this.detailVolume())
                  .fontSize(AppTheme.FONT_TINY)
                  .fontColor(AppTheme.TEXT_SECONDARY)
                  .padding({ left: AppTheme.SPACE_SM, right: AppTheme.SPACE_SM, top: 2, bottom: 2 })
                  .backgroundColor(AppTheme.GAUGE_TRACK)
                  .borderRadius(AppTheme.SPACE_SM)
                  .margin({ right: AppTheme.SPACE_SM, bottom: AppTheme.SPACE_XS })
              }
              Text(this.detailLog.temperature === DrinkTemperature.HOT
                ? $r('app.string.coffeeLogHot')
                : $r('app.string.coffeeLogIced'))
                .fontSize(AppTheme.FONT_TINY)
                .fontColor(AppTheme.TEXT_SECONDARY)
                .padding({ left: AppTheme.SPACE_SM, right: AppTheme.SPACE_SM, top: 2, bottom: 2 })
                .backgroundColor(AppTheme.GAUGE_TRACK)
                .borderRadius(AppTheme.SPACE_SM)
                .margin({ right: AppTheme.SPACE_SM, bottom: AppTheme.SPACE_XS })
              if (this.detailLog.template) {
                Text($r('app.string.recordDetailTemplate'))
                  .fontSize(AppTheme.FONT_TINY)
                  .fontColor(AppTheme.ACCENT)
                  .padding({ left: AppTheme.SPACE_SM, right: AppTheme.SPACE_SM, top: 2, bottom: 2 })
                  .backgroundColor(AppTheme.ACCENT_SOFT)
                  .borderRadius(AppTheme.SPACE_SM)
                  .margin({ right: AppTheme.SPACE_SM, bottom: AppTheme.SPACE_XS })
              }
            }
            .width('100%')

            Divider().color(AppTheme.DIVIDER)

            Row({ space: AppTheme.SPACE_SM }) {
              this.detailStat($r('app.string.coffeeLogCaffeine'),
                this.formatNumber(this.detailLog.caffeineMg), 'mg')
              this.detailStat($r('app.string.coffeeLogSugar'),
                this.formatNumber(this.detailLog.sugarG), 'g')
              this.detailStat($r('app.string.coffeeLogCalories'),
                this.formatNumber(this.detailLog.caloriesKcal), 'kcal')
            }
            .width('100%')

            if (this.detailLog.beanName.length > 0) {
              this.detailInfoRow($r('app.string.recordDetailBean'),
                `${this.detailLog.beanName} · ${this.detailLog.doseGrams}g`)
            }
            if (this.detailLog.cost > 0) {
              this.detailInfoRow($r('app.string.recordDetailCost'),
                `¥${this.formatNumber(this.detailLog.cost)}`)
            }
            this.detailRating()
            if (this.detailLog.note.length > 0) {
              Column({ space: AppTheme.SPACE_XS }) {
                Text($r('app.string.recordDetailNote'))
                  .fontSize(AppTheme.FONT_CAPTION)
                  .fontColor(AppTheme.TEXT_SECONDARY)
                  .width('100%')
                Text(this.detailLog.note)
                  .fontSize(AppTheme.FONT_BODY)
                  .fontColor(AppTheme.TEXT_PRIMARY)
                  .width('100%')
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ left: AppTheme.PAGE_PADDING, right: AppTheme.PAGE_PADDING, top: AppTheme.SPACE_SM })
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .align(Alignment.TopStart)

        Divider().color(AppTheme.DIVIDER)
        Text($r('app.string.recordDetailDelete'))
          .fontSize(AppTheme.FONT_BODY)
          .fontColor(AppTheme.ERROR)
          .height(AppTheme.RECOMMENDED_TOUCH)
          .width('100%')
          .textAlign(TextAlign.Center)
          .onClick(() => {
            this.confirmDelete(this.detailLog);
          })
          .margin({ bottom: this.bottomInset() })
      }
      .width('100%')
      .height('46%')
      .backgroundColor(AppTheme.CARD_BG)
      .borderRadius({ topLeft: AppTheme.SHEET_RADIUS, topRight: AppTheme.SHEET_RADIUS })
      .transition(TransitionEffect.move(TransitionEdge.BOTTOM)
        .animation({ duration: 250, curve: Curve.EaseOut }))
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  pageContent() {
    Scroll() {
      Column({ space: AppTheme.SPACE_MD }) {
        this.pageHeader()
        this.calendarCard()
        this.recordsHeader()
        this.intakeCard()

        if (this.records.length === 0) {
          this.emptyRecords()
        } else {
          ForEach(this.records, (log: CoffeeLog) => {
            this.logRow(log)
          }, (log: CoffeeLog) => log.id)
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({
        left: AppTheme.PAGE_PADDING,
        right: AppTheme.PAGE_PADDING,
        top: this.topInset(),
        bottom: AppTheme.CONTENT_BOTTOM_INSET_TABS
      })
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .align(Alignment.TopStart)
    .backgroundColor(AppTheme.BG)
  }

  build() {
    Stack() {
      if (this.pageEpoch) {
        this.pageContent()
      } else {
        this.pageContent()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppTheme.BG)
    .bindContentCover(this.detailVisible, this.recordDetailSheet, {
      backgroundColor: Color.Transparent,
      modalTransition: ModalTransition.NONE,
      onDisappear: () => {
        this.detailVisible = false;
      }
    })
  }
}
