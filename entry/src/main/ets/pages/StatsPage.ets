import { AppTheme } from '../common/AppTheme';
import { AppNav, AppRoutes } from '../common/AppRoutes';
import { BeanRules } from '../domain/bean';
import { CoffeeCategory, CoffeeLimits, CoffeeLog, CoffeeLogRules, DrinkTemperature, IntakeTotals, VolumeUnit } from '../domain/coffee-log';
import { CoffeeLogVM } from '../viewmodels/CoffeeLogVM';
import { StickerImageService } from '../services/sticker-image';
import { CapsuleFill, GlassCapsule } from '../components/GlassCapsule';

/** 记录列表作用域胶囊的固定宽度（图标 + 「全月/今天/M月D日」+ 左右内边距）。 */
const SCOPE_CHIP_WIDTH: number = AppTheme.MIN_TOUCH * 2 + AppTheme.SPACE_LG;

/** 记录列表的作用域：全月（默认）或单日。 */
const LIST_SCOPE_MONTH: number = 0;
const LIST_SCOPE_DAY: number = 1;

/** 当日摄入进度条的三种量。 */
const INTAKE_CAFFEINE: number = 0;
const INTAKE_SUGAR: number = 1;
const INTAKE_CALORIES: number = 2;

/** 当日统计卡片（三角按钮展开）的六个格子。 */
const DAY_CUPS: number = 0;
const DAY_AVG_CUP: number = 1;
const DAY_CALORIES: number = 2;
const DAY_SUGAR: number = 3;
const DAY_FIRST_CUP: number = 4;
const DAY_LAST_CUP: number = 5;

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
  /** 列表默认只看今天；点胶囊切到全月（选中态）。 */
  @State private listScope: number = LIST_SCOPE_DAY;
  @State private records: CoffeeLog[] = [];
  @State private totals: IntakeTotals = new IntakeTotals(0, 0, 0, 0);
  @State private cardDate: string = '';
  /** 当日统计卡片默认收起，三角按钮展开（带过渡动效）。 */
  @State private dayStatsExpanded: boolean = false;
  @State private firstCup: string = '';
  @State private lastCup: string = '';
  /** 日志增删后翻转，强制重建页面内容，避免同 key 子树复用旧值。 */
  @State private pageEpoch: boolean = false;
  @State private detailVisible: boolean = false;
  @State private detailLog: CoffeeLog = new CoffeeLog('', '', '', '', 0, 0, 0, 0, '', '', -1, 0, 0, 0, 0, 0, '', false, '', 1);
  /** 每天最新一条带照片贴纸的记录（月历格子叠加用）；随 syncState 重建。 */
  private dayStickers: Map<string, CoffeeLog> = new Map();
  /** 正在删除的记录 id：防止重复提交，离页后不再改界面。 */
  private deletingLogId: string = '';
  private left: boolean = false;

  aboutToAppear(): void {
    this.left = false;
    if (this.selectedDate.length === 0) {
      this.selectedDate = CoffeeLogVM.today();
    }
    this.syncState();
  }

  aboutToDisappear(): void {
    this.left = true;
  }

  onLogsChanged(): void {
    this.syncState();
    this.pageEpoch = !this.pageEpoch;
  }

  private syncState(): void {
    this.cardDate = this.selectedDate;
    this.totals = CoffeeLogVM.totalForDate(this.cardDate);
    this.records = this.listScope === LIST_SCOPE_DAY
      ? CoffeeLogVM.forDate(this.selectedDate)
      : CoffeeLogVM.between(this.monthRangeStart(), this.monthRangeEnd());
    this.syncStickers();
    this.syncCupTimes();
  }

  /** 按日期缓存贴纸（只取当天最晚的一条），避免月历每格重复解码全量记录。 */
  private syncStickers(): void {
    const map: Map<string, CoffeeLog> = new Map();
    const all: CoffeeLog[] = CoffeeLogVM.logs();
    for (let index = 0; index < all.length; index++) {
      const log: CoffeeLog = all[index];
      if (log.imageUri.length === 0) {
        continue;
      }
      const existing: CoffeeLog | undefined = map.get(log.date);
      if (existing === undefined || log.time > existing.time) {
        map.set(log.date, log);
      }
    }
    this.dayStickers = map;
  }

  private daySticker(day: number): CoffeeLog | null {
    const log: CoffeeLog | undefined = this.dayStickers.get(this.dayKey(day));
    return log === undefined ? null : log;
  }

  private dayStickerUri(day: number): string {
    const log: CoffeeLog | null = this.daySticker(day);
    return log === null ? '' : log.imageUri;
  }

  private dayStickerScale(day: number): number {
    const log: CoffeeLog | null = this.daySticker(day);
    return log === null ? 1 : log.imageScale;
  }

  private monthRangeStart(): string {
    const first: Date = this.monthFirst();
    return BeanRules.makeDateKey(first.getFullYear(), first.getMonth() + 1, 1);
  }

  private monthRangeEnd(): string {
    const first: Date = this.monthFirst();
    return BeanRules.makeDateKey(first.getFullYear(), first.getMonth() + 1, this.monthDays());
  }

  /** 首杯 / 末杯取卡片日期当天有时间的记录（`HH:mm`，可直接比字符串）。 */
  private syncCupTimes(): void {
    const logs: CoffeeLog[] = CoffeeLogVM.forDate(this.cardDate);
    let first: string = '';
    let last: string = '';
    for (let index = 0; index < logs.length; index++) {
      const time: string = logs[index].time;
      if (time.length === 0) {
        continue;
      }
      if (first.length === 0 || time < first) {
        first = time;
      }
      if (last.length === 0 || time > last) {
        last = time;
      }
    }
    this.firstCup = first;
    this.lastCup = last;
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
    const first: Date = this.monthFirst();
    this.selectedDate = BeanRules.makeDateKey(first.getFullYear(), first.getMonth() + 1, 1);
    this.syncState();
  }

  /** 「全月 / 今天」胶囊：全月是选中态，点一下切到单日列表，再点回全月。 */
  private toggleListScope(): void {
    if (this.listScope === LIST_SCOPE_MONTH) {
      this.listScope = LIST_SCOPE_DAY;
      this.monthOffset = 0;
      this.selectedDate = CoffeeLogVM.today();
    } else {
      this.listScope = LIST_SCOPE_MONTH;
    }
    this.syncState();
  }

  private selectDay(day: number): void {
    this.selectedDate = this.dayKey(day);
    // 点日历某天：下方记录列表跟着切到那一天。
    this.listScope = LIST_SCOPE_DAY;
    this.syncState();
  }

  private cardTitle(): Resource {
    return this.cardDate === CoffeeLogVM.today()
      ? $r('app.string.statsIntakeToday')
      : $r('app.string.statsIntakeDay');
  }

  /** 胶囊文案：全月（选中）/ 今天或所选日期（未选中）。 */
  private scopeLabel(): Resource {
    if (this.listScope === LIST_SCOPE_MONTH) {
      return $r('app.string.statsFullMonth');
    }
    if (this.selectedDate === CoffeeLogVM.today()) {
      return $r('app.string.statsToday');
    }
    const parts: number[] = BeanRules.dateParts(this.selectedDate);
    return $r('app.string.dateMonthDay', parts[1], parts[2]);
  }

  private recordStatus(): Resource {
    return this.totals.count > 0
      ? $r('app.string.statsRecordCount', this.totals.count)
      : $r('app.string.statsNoRecords');
  }

  private formatNumber(value: number): string {
    if (!Number.isFinite(value)) {
      return '0';
    }
    const rounded: number = Math.round(value * 1000000) / 1000000;
    return `${rounded}`;
  }

  private percentOf(value: number, limit: number): number {
    return CoffeeLogVM.percent(value, limit);
  }

  private intakeLabel(kind: number): Resource {
    if (kind === INTAKE_CAFFEINE) {
      return $r('app.string.statsCaffeine');
    }
    if (kind === INTAKE_SUGAR) {
      return $r('app.string.statsSugar');
    }
    return $r('app.string.statsCalories');
  }

  /** 进度条数值 / 比例均在 Builder 内读取（参数化 @Builder 按值传递会冻结快照）。 */
  private intakeValueText(kind: number): string {
    if (kind === INTAKE_CAFFEINE) {
      return `${this.formatNumber(this.totals.caffeineMg)} mg / ${CoffeeLimits.CAFFEINE_MG} mg`;
    }
    if (kind === INTAKE_SUGAR) {
      return `${this.formatNumber(this.totals.sugarG)} g / ${CoffeeLimits.SUGAR_G} g`;
    }
    return `${this.formatNumber(this.totals.caloriesKcal)} kcal / ${CoffeeLimits.CALORIES_KCAL} kcal`;
  }

  private intakeRatio(kind: number): number {
    if (kind === INTAKE_CAFFEINE) {
      return this.percentOf(this.totals.caffeineMg, CoffeeLimits.CAFFEINE_MG) / 100;
    }
    if (kind === INTAKE_SUGAR) {
      return this.totals.sugarG / CoffeeLimits.SUGAR_G;
    }
    return this.totals.caloriesKcal / CoffeeLimits.CALORIES_KCAL;
  }

  private dayStatLabel(kind: number): Resource {
    const today: boolean = this.cardDate === CoffeeLogVM.today();
    if (kind === DAY_CUPS) {
      return today ? $r('app.string.statsTodayCups') : $r('app.string.statsDayCups');
    }
    if (kind === DAY_AVG_CUP) {
      return $r('app.string.statsDayAvgCup');
    }
    if (kind === DAY_CALORIES) {
      return today ? $r('app.string.statsTodayCalories') : $r('app.string.statsDayCalories');
    }
    if (kind === DAY_SUGAR) {
      return today ? $r('app.string.statsTodaySugar') : $r('app.string.statsDaySugar');
    }
    return kind === DAY_FIRST_CUP
      ? $r('app.string.statsDayFirstCup')
      : $r('app.string.statsDayLastCup');
  }

  private hasDayStat(kind: number): boolean {
    if (kind === DAY_CUPS || kind === DAY_AVG_CUP || kind === DAY_CALORIES || kind === DAY_SUGAR) {
      return this.totals.count > 0;
    }
    return kind === DAY_FIRST_CUP ? this.firstCup.length > 0 : this.lastCup.length > 0;
  }

  private dayStatValue(kind: number): ResourceStr {
    if (!this.hasDayStat(kind)) {
      return $r('app.string.statsValueEmpty');
    }
    if (kind === DAY_CUPS) {
      return `${this.totals.count}`;
    }
    if (kind === DAY_AVG_CUP) {
      return this.formatNumber(Math.round(this.totals.caffeineMg / this.totals.count));
    }
    if (kind === DAY_CALORIES) {
      return this.formatNumber(this.totals.caloriesKcal);
    }
    if (kind === DAY_SUGAR) {
      return this.formatNumber(this.totals.sugarG);
    }
    return kind === DAY_FIRST_CUP ? this.firstCup : this.lastCup;
  }

  private dayStatUnit(kind: number): ResourceStr {
    if (kind === DAY_CUPS) {
      return $r('app.string.cupUnit');
    }
    if (kind === DAY_AVG_CUP) {
      return $r('app.string.statsMgUnit');
    }
    if (kind === DAY_CALORIES) {
      return 'kcal';
    }
    if (kind === DAY_SUGAR) {
      return 'g';
    }
    return '';
  }

  private toast(message: Resource): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message });
    } catch (error) {
      // Toast 属于可选反馈。
    }
  }

  private confirmDelete(log: CoffeeLog): void {
    if (this.deletingLogId.length > 0 || this.left) {
      return;
    }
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
          this.deleteLog(log);
        }
      }
    });
  }

  private async deleteLog(log: CoffeeLog): Promise<void> {
    if (this.deletingLogId.length > 0 || this.left) {
      return;
    }
    const logId: string = log.id;
    this.deletingLogId = logId;
    let ok: boolean = false;
    try {
      ok = await CoffeeLogVM.remove(logId);
    } catch (error) {
      ok = false;
    }
    this.deletingLogId = '';
    if (this.left) {
      return;
    }
    if (ok) {
      this.toast($r('app.string.statsDeleted'));
      if (this.detailLog.id === logId) {
        this.detailVisible = false;
      }
      return;
    }
    this.toast($r('app.string.globalErrorMessage'));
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

      if (this.dayStickerUri(day).length > 0) {
        Image(this.dayStickerUri(day))
          .width(AppTheme.CALENDAR_CELL_HEIGHT * this.dayStickerScale(day))
          .height(AppTheme.CALENDAR_CELL_HEIGHT * this.dayStickerScale(day))
          .objectFit(ImageFit.Contain)
          .hitTestBehavior(HitTestMode.None)
          .accessibilityText($r('app.string.coffeeLogPhotoSection'))
      }
    }
    .width('100%')
    .height(AppTheme.CALENDAR_CELL_HEIGHT)
    .borderRadius(AppTheme.SPACE_MD)
    .backgroundColor(this.selectedDate === this.dayKey(day) ? AppTheme.ACCENT : AppTheme.GAUGE_TRACK)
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
  intakeRow(kind: number) {
    Column({ space: AppTheme.SPACE_XS }) {
      Row() {
        Text(this.intakeLabel(kind))
          .fontSize(AppTheme.FONT_CAPTION)
          .fontColor(AppTheme.TEXT_SECONDARY)
        Blank()
        Text(this.intakeValueText(kind))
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
          .width(`${Math.min(100, Math.max(0, this.intakeRatio(kind) * 100))}%`)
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
  dayStatTile(kind: number) {
    Column({ space: AppTheme.SPACE_XS }) {
      Text(this.dayStatLabel(kind))
        .fontSize(AppTheme.FONT_TINY)
        .fontColor(AppTheme.TEXT_TERTIARY)
      Row({ space: 2 }) {
        Text(this.dayStatValue(kind))
          .fontSize(AppTheme.FONT_TITLE)
          .fontWeight(AppTheme.WEIGHT_MEDIUM)
          .fontColor(this.hasDayStat(kind) ? AppTheme.TEXT_PRIMARY : AppTheme.TEXT_TERTIARY)
        if (this.hasDayStat(kind)) {
          Text(this.dayStatUnit(kind))
            .fontSize(AppTheme.FONT_TINY)
            .fontColor(AppTheme.TEXT_TERTIARY)
            .padding({ bottom: 2 })
        }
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
  dayStatsGrid() {
    Column({ space: AppTheme.SPACE_SM }) {
      Row({ space: AppTheme.SPACE_SM }) {
        this.dayStatTile(DAY_CUPS)
        this.dayStatTile(DAY_AVG_CUP)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      Row({ space: AppTheme.SPACE_SM }) {
        this.dayStatTile(DAY_CALORIES)
        this.dayStatTile(DAY_SUGAR)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      Row({ space: AppTheme.SPACE_SM }) {
        this.dayStatTile(DAY_FIRST_CUP)
        this.dayStatTile(DAY_LAST_CUP)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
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
            Text(`${this.percentOf(this.totals.caffeineMg, CoffeeLimits.CAFFEINE_MG)}%`)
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

        Row({ space: AppTheme.SPACE_XS }) {
          Text($r('app.string.statsLimit', CoffeeLimits.CAFFEINE_MG))
            .fontSize(AppTheme.FONT_TINY)
            .fontColor(AppTheme.TEXT_SECONDARY)
            .height(30)
            .padding({ left: AppTheme.SPACE_SM, right: AppTheme.SPACE_SM })
            .backgroundColor(AppTheme.GAUGE_TRACK)
            .borderRadius(15)

          Stack() {
            SymbolGlyph($r('sys.symbol.chevron_down'))
              .fontSize(AppTheme.ICON_SM)
              .fontColor([AppTheme.TEXT_TERTIARY])
              // 展开时旋转 180°，旋转本身由 animateTo 补间。
              .rotate({ angle: this.dayStatsExpanded ? 180 : 0 })
          }
          .width(AppTheme.MIN_TOUCH)
          .height(AppTheme.MIN_TOUCH)
          .borderRadius(AppTheme.MIN_TOUCH / 2)
          .accessibilityText(this.dayStatsExpanded
            ? $r('app.string.statsCollapseDay')
            : $r('app.string.statsExpandDay'))
          .onClick(() => {
            this.getUIContext().animateTo({ duration: 220, curve: Curve.EaseOut }, () => {
              this.dayStatsExpanded = !this.dayStatsExpanded;
            });
          })
        }
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      this.intakeRow(INTAKE_CAFFEINE)
      this.intakeRow(INTAKE_SUGAR)
      this.intakeRow(INTAKE_CALORIES)

      if (this.dayStatsExpanded) {
        Column({ space: AppTheme.SPACE_MD }) {
          Divider().color(AppTheme.DIVIDER)
          this.dayStatsGrid()
        }
        .width('100%')
        .transition(TransitionEffect.OPACITY
          .combine(TransitionEffect.translate({ y: -AppTheme.SPACE_SM }))
          .animation({ duration: 220, curve: Curve.EaseOut }))
      }

      Row({ space: AppTheme.SPACE_XS }) {
        SymbolGlyph($r('sys.symbol.info_circle'))
          .fontSize(AppTheme.FONT_CAPTION)
          .fontColor([AppTheme.TEXT_TERTIARY])
        Text($r('app.string.statsIntakeTip'))
          .fontSize(AppTheme.FONT_TINY)
          .fontColor(AppTheme.TEXT_TERTIARY)
          .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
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
      Blank()
      GlassCapsule({
        fixedWidth: SCOPE_CHIP_WIDTH,
        capsuleHeight: 36,
        capsuleRadius: 18,
        solid: this.scopeSolid(),
        capsuleFill: this.scopeSolid() ? CapsuleFill.AccentSoft : CapsuleFill.Card
      }) {
        Row({ space: AppTheme.SPACE_XS }) {
          SymbolGlyph($r('sys.symbol.calendar'))
            .fontSize(AppTheme.ICON_SM)
            .fontColor([this.listScope === LIST_SCOPE_MONTH ? AppTheme.ACCENT : AppTheme.TEXT_SECONDARY])
          Text(this.scopeLabel())
            .fontSize(AppTheme.FONT_CAPTION)
            .fontColor(this.listScope === LIST_SCOPE_MONTH ? AppTheme.ACCENT : AppTheme.TEXT_SECONDARY)
            .maxLines(1)
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .accessibilityText(this.scopeLabel())
        .onClick(() => {
          this.toggleListScope();
        })
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  /** 全月是选中态（实底）；未选中时才有材质层。 */
  private scopeSolid(): boolean {
    return this.listScope === LIST_SCOPE_MONTH;
  }

  @Builder
  logThumb(log: CoffeeLog) {
    Stack({ alignContent: Alignment.Center }) {
      if (log.imageUri.length > 0) {
        Image(log.imageUri)
          .width('100%')
          .height('100%')
          .objectFit(StickerImageService.isCutout(log.imageUri) ? ImageFit.Contain : ImageFit.Cover)
          .accessibilityText($r('app.string.coffeeLogPhotoSection'))
      } else {
        SymbolGlyph($r('sys.symbol.cup_fill'))
          .fontSize(AppTheme.ICON_MD)
          .fontColor([AppTheme.ACCENT])
      }
    }
    .width(AppTheme.BEAN_THUMB_SIZE)
    .height(AppTheme.BEAN_THUMB_SIZE)
    .borderRadius(AppTheme.ROW_RADIUS)
    .backgroundColor(AppTheme.ACCENT_SOFT)
    .clip(true)
  }

  @Builder
  logRow(log: CoffeeLog) {
    Row({ space: AppTheme.SPACE_MD }) {
      this.logThumb(log)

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
          if (this.listScope === LIST_SCOPE_MONTH) {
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
                `${this.detailLog.beanName} · ${this.formatNumber(this.detailLog.doseGrams)}g`)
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
        Row() {
          Text($r('app.string.recordDetailEdit'))
            .fontSize(AppTheme.FONT_BODY)
            .fontColor(AppTheme.ACCENT)
            .height(AppTheme.RECOMMENDED_TOUCH)
            .layoutWeight(1)
            .textAlign(TextAlign.Center)
            .onClick(() => {
              if (this.deletingLogId.length > 0) {
                return;
              }
              const logId: string = this.detailLog.id;
              this.detailVisible = false;
              AppNav.push(AppRoutes.COFFEE_LOG_EDIT, logId);
            })
          Text($r('app.string.recordDetailDelete'))
            .fontSize(AppTheme.FONT_BODY)
            .fontColor(AppTheme.ERROR)
            .height(AppTheme.RECOMMENDED_TOUCH)
            .layoutWeight(1)
            .textAlign(TextAlign.Center)
            .onClick(() => {
              this.confirmDelete(this.detailLog);
            })
        }
        .width('100%')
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
