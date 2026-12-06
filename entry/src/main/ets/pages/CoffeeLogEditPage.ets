import { HdsNavDestination, HdsNavDestinationTitleMode } from '@kit.UIDesignKit';
import { AppNav } from '../common/AppRoutes';
import { AppTheme } from '../common/AppTheme';
import { immersiveTitleBar, titleBarAction } from '../common/HdsTitleBar';
import { Bean, BeanRules } from '../domain/bean';
import {
  CoffeeCategory,
  CoffeeLog,
  CoffeeLogRules,
  DrinkTemperature,
  VolumeUnit
} from '../domain/coffee-log';
import { BeanVM } from '../viewmodels/BeanVM';
import { CoffeeLogVM } from '../viewmodels/CoffeeLogVM';

const PRESET_CAFFEINE: number = 0;
const PRESET_SUGAR: number = 1;
const PRESET_CALORIES: number = 2;

/**
 * 添加咖啡记录（二级页面）。
 *
 * 参考图结构：时间与名称 → 品类与规格 → 咖啡/糖/热量 → 可选信息。
 * 去掉了照片贴纸；杯型改为手动容量并支持 ml/oz。
 * 咖啡因 / 糖 / 热量仍由用户手动调整，品类只负责填入参考值。
 */
@Component
export struct CoffeeLogEditPage {
  @Prop initialBeanId: string = '';
  @StorageProp('safeAreaBottomPx') safeAreaBottomPx: number = 0;
  @State private date: string = '';
  @State private timeText: string = '';
  @State private drinkName: string = '';
  @State private category: number = CoffeeCategory.LATTE;
  @State private volumeText: string = '300';
  @State private volumeUnit: number = VolumeUnit.ML;
  @State private temperature: number = DrinkTemperature.HOT;
  @State private caffeineMg: number = 75;
  @State private sugarG: number = 0;
  @State private caloriesKcal: number = 190;
  @State private costText: string = '';
  @State private rating: number = 0;
  @State private note: string = '';
  @State private template: boolean = false;
  @State private beans: Bean[] = [];
  @State private selectedBeanId: string = '';

  private categories: number[] = [
    CoffeeCategory.AMERICANO,
    CoffeeCategory.LATTE,
    CoffeeCategory.POUR_OVER,
    CoffeeCategory.DIRTY,
    CoffeeCategory.COLD_BREW,
    CoffeeCategory.SUPER_EXTRACTION,
    CoffeeCategory.FLAT_WHITE
  ];

  aboutToAppear(): void {
    this.date = CoffeeLogVM.today();
    const now: Date = new Date();
    this.timeText = `${this.pad(now.getHours())}:${this.pad(now.getMinutes())}`;
    this.refreshBeans();
    if (this.initialBeanId.length > 0) {
      this.selectedBeanId = this.initialBeanId;
      this.refreshBeans();
    }
  }

  private refreshBeans(): void {
    this.beans = BeanVM.beans();
    if (this.selectedBeanId.length > 0) {
      let exists: boolean = false;
      for (let index = 0; index < this.beans.length; index++) {
        if (this.beans[index].id === this.selectedBeanId) {
          exists = true;
        }
      }
      if (!exists) {
        this.selectedBeanId = '';
      }
    }
  }

  private pad(value: number): string {
    return value < 10 ? `0${value}` : `${value}`;
  }

  private toast(message: Resource): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message });
    } catch (error) {
      // Toast 属于可选反馈。
    }
  }

  private dateParts(): number[] {
    return BeanRules.dateParts(this.date);
  }

  private weekdayLabel(): Resource {
    const parsed: Date | null = BeanRules.parseDate(this.date);
    const weekday: number = parsed === null ? 0 : parsed.getDay();
    if (weekday === 1) {
      return $r('app.string.weekMonday');
    }
    if (weekday === 2) {
      return $r('app.string.weekTuesday');
    }
    if (weekday === 3) {
      return $r('app.string.weekWednesday');
    }
    if (weekday === 4) {
      return $r('app.string.weekThursday');
    }
    if (weekday === 5) {
      return $r('app.string.weekFriday');
    }
    if (weekday === 6) {
      return $r('app.string.weekSaturday');
    }
    return $r('app.string.weekSunday');
  }

  private timeHour12(): number {
    const parts: string[] = this.timeText.split(':');
    const hour: number = parts.length > 0 ? Number(parts[0]) : 8;
    const value: number = hour % 12;
    return value === 0 ? 12 : value;
  }

  private timeMinuteText(): string {
    const parts: string[] = this.timeText.split(':');
    return parts.length > 1 ? parts[1] : '00';
  }

  private timeSuffix(): Resource {
    const parts: string[] = this.timeText.split(':');
    const hour: number = parts.length > 0 ? Number(parts[0]) : 8;
    return hour < 12 ? $r('app.string.timeAm') : $r('app.string.timePm');
  }

  private openDatePicker(): void {
    const parsed: Date | null = BeanRules.parseDate(this.date);
    const selected: Date = parsed === null ? new Date() : parsed;
    this.getUIContext().showDatePickerDialog({
      start: new Date(2000, 0, 1),
      end: new Date(),
      selected: selected,
      onDateAccept: (value: Date) => {
        this.date = BeanRules.makeDateKey(value.getFullYear(), value.getMonth() + 1, value.getDate());
      }
    });
  }

  private openTimePicker(): void {
    const parts: string[] = this.timeText.split(':');
    const hour: number = parts.length > 0 ? Number(parts[0]) : 8;
    const minute: number = parts.length > 1 ? Number(parts[1]) : 0;
    this.getUIContext().showTimePickerDialog({
      selected: new Date(2000, 0, 1, hour, minute),
      useMilitaryTime: true,
      onAccept: (value: TimePickerResult) => {
        this.timeText = `${this.pad(value.hour)}:${this.pad(value.minute)}`;
      }
    });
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

  private categoryIcon(category: number): Resource {
    if (category === CoffeeCategory.AMERICANO) {
      return $r('sys.symbol.cup');
    }
    if (category === CoffeeCategory.COCONUT_LATTE) {
      return $r('sys.symbol.leaf');
    }
    if (category === CoffeeCategory.FLAT_WHITE) {
      return $r('sys.symbol.drop_halffull');
    }
    if (category === CoffeeCategory.POUR_OVER) {
      return $r('sys.symbol.drop');
    }
    if (category === CoffeeCategory.DIRTY) {
      return $r('sys.symbol.drop_fill');
    }
    if (category === CoffeeCategory.COLD_BREW) {
      return $r('sys.symbol.snowflake');
    }
    if (category === CoffeeCategory.SUPER_EXTRACTION) {
      return $r('sys.symbol.bolt_fill');
    }
    return $r('sys.symbol.cup_fill');
  }

  private selectCategory(category: number): void {
    this.category = category;
    this.caffeineMg = CoffeeLogRules.caffeineReference(category);
    this.caloriesKcal = CoffeeLogRules.caloriesReference(category);
  }

  private volumeValue(): number {
    const value: number = Number(this.volumeText);
    return Number.isNaN(value) ? 0 : Math.max(0, value);
  }

  private switchVolumeUnit(unit: number): void {
    if (unit === this.volumeUnit) {
      return;
    }
    const ml: number = CoffeeLogRules.toMl(this.volumeValue(), this.volumeUnit);
    this.volumeUnit = unit;
    this.volumeText = `${CoffeeLogRules.toDisplayVolume(ml, unit)}`;
  }

  private changeCaffeine(delta: number): void {
    this.caffeineMg = Math.max(CoffeeLogRules.CAFFEINE_MIN,
      Math.min(CoffeeLogRules.CAFFEINE_MAX, this.caffeineMg + delta));
  }

  private sugarLabel(value: number): ResourceStr {
    if (value === 0) {
      return $r('app.string.coffeeLogSugarNo');
    }
    if (value === 5) {
      return $r('app.string.coffeeLogSugarSlight');
    }
    if (value === 10) {
      return $r('app.string.coffeeLogSugarLess');
    }
    if (value === 15) {
      return $r('app.string.coffeeLogSugarLessMore');
    }
    if (value === 20) {
      return $r('app.string.coffeeLogSugarStandard');
    }
    if (value === 35) {
      return $r('app.string.coffeeLogSugar35');
    }
    return $r('app.string.coffeeLogSugar50');
  }

  private presetLabel(kind: number, value: number): ResourceStr {
    if (kind === PRESET_SUGAR) {
      return this.sugarLabel(value);
    }
    if (kind === PRESET_CALORIES && value === 0) {
      return $r('app.string.coffeeLogCaloriesUnset');
    }
    return `${value}`;
  }

  private selectPreset(kind: number, value: number): void {
    if (kind === PRESET_CAFFEINE) {
      this.caffeineMg = value;
    } else if (kind === PRESET_SUGAR) {
      this.sugarG = value;
    } else {
      this.caloriesKcal = value;
    }
  }

  private isPreset(kind: number, value: number): boolean {
    if (kind === PRESET_CAFFEINE) {
      return this.caffeineMg === value;
    }
    if (kind === PRESET_SUGAR) {
      return this.sugarG === value;
    }
    return this.caloriesKcal === value;
  }

  private selectedBean(): Bean | null {
    for (let index = 0; index < this.beans.length; index++) {
      if (this.beans[index].id === this.selectedBeanId) {
        return this.beans[index];
      }
    }
    return null;
  }

  private selectedRemain(): number {
    const bean: Bean | null = this.selectedBean();
    return bean === null ? 0 : Math.floor(BeanRules.remainOf(bean));
  }

  private beanOptions(): SelectOption[] {
    const options: SelectOption[] = [];
    options.push({ value: $r('app.string.coffeeLogBeanNone') });
    for (let index = 0; index < this.beans.length; index++) {
      options.push({ value: this.beans[index].name });
    }
    return options;
  }

  private beanIndex(): number {
    for (let index = 0; index < this.beans.length; index++) {
      if (this.beans[index].id === this.selectedBeanId) {
        return index + 1;
      }
    }
    return 0;
  }

  private onBeanSelected(index: number): void {
    if (index <= 0) {
      this.selectedBeanId = '';
      return;
    }
    if (index - 1 < this.beans.length) {
      this.selectedBeanId = this.beans[index - 1].id;
    }
  }

  private saveLog(): void {
    const volume: number = this.volumeValue();
    if (volume <= 0) {
      this.toast($r('app.string.coffeeLogVolumeRequired'));
      return;
    }
    const bean: Bean | null = this.selectedBean();
    const drinkName: string = this.drinkName.trim();
    const fallbackName: string = bean === null ? '' : bean.name;
    const log: CoffeeLog = new CoffeeLog(
      `${Date.now()}`,
      this.date,
      bean === null ? '' : bean.id,
      fallbackName,
      bean === null ? 0 : CoffeeLogRules.DEFAULT_DOSE_GRAMS,
      Math.max(0, this.caffeineMg),
      Math.max(0, this.sugarG),
      Math.max(0, this.caloriesKcal),
      this.timeText,
      drinkName.length > 0 ? drinkName : fallbackName,
      this.category,
      CoffeeLogRules.toMl(volume, this.volumeUnit),
      this.volumeUnit,
      this.temperature,
      this.costValue(),
      this.rating,
      this.note.trim(),
      this.template
    );
    CoffeeLogVM.add(log);
    this.toast($r('app.string.coffeeLogSaved'));
    AppNav.back();
  }

  private costValue(): number {
    const value: number = Number(this.costText);
    return Number.isNaN(value) ? 0 : Math.max(0, value);
  }

  private bottomInset(): number {
    return this.safeAreaBottomPx > 0
      ? this.getUIContext().px2vp(this.safeAreaBottomPx)
      : 0;
  }

  @Builder
  categoryChip(value: number) {
    Column({ space: AppTheme.SPACE_XS }) {
      SymbolGlyph(this.categoryIcon(value))
        .fontSize(AppTheme.ICON_MD)
        .fontColor([this.category === value ? AppTheme.ACCENT : AppTheme.TEXT_SECONDARY])
      Text(this.categoryLabel(value))
        .fontSize(AppTheme.FONT_TINY)
        .fontColor(this.category === value ? AppTheme.ACCENT : AppTheme.TEXT_SECONDARY)
        .maxLines(1)
    }
    .width('100%')
    .height(AppTheme.CONTROL_TILE_HEIGHT)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .backgroundColor(this.category === value ? AppTheme.ACCENT_SOFT : AppTheme.GAUGE_TRACK)
    .borderRadius(AppTheme.ROW_RADIUS)
    .border({
      width: this.category === value ? 1 : 0,
      color: AppTheme.ACCENT
    })
    .onClick(() => {
      this.selectCategory(value);
    })
  }

  @Builder
  presetChip(kind: number, value: number) {
    Text(this.presetLabel(kind, value))
      .fontSize(AppTheme.FONT_CAPTION)
      .fontColor(this.isPreset(kind, value) ? AppTheme.ON_ACCENT : AppTheme.TEXT_SECONDARY)
      .height(32)
      .padding({ left: AppTheme.SPACE_MD, right: AppTheme.SPACE_MD })
      .backgroundColor(this.isPreset(kind, value) ? AppTheme.ACCENT : AppTheme.GAUGE_TRACK)
      .borderRadius(16)
      .margin({ right: AppTheme.SPACE_SM, bottom: AppTheme.SPACE_SM })
      .textAlign(TextAlign.Center)
      .onClick(() => {
        this.selectPreset(kind, value);
      })
  }

  @Builder
  stepButton(icon: Resource, enabled: boolean, delta: number) {
    Stack() {
      SymbolGlyph(icon)
        .fontSize(AppTheme.ICON_MD)
        .fontColor([enabled ? AppTheme.TEXT_PRIMARY : AppTheme.TEXT_TERTIARY])
    }
    .width(AppTheme.MIN_TOUCH)
    .height(AppTheme.MIN_TOUCH)
    .borderRadius(AppTheme.MIN_TOUCH / 2)
    .backgroundColor(AppTheme.GAUGE_TRACK)
    .opacity(enabled ? 1 : 0.5)
    .enabled(enabled)
    .onClick(() => {
      if (enabled) {
        this.changeCaffeine(delta);
      }
    })
  }

  @Builder
  intakeCardHeader(title: Resource, value: string, unit: string) {
    Row({ space: AppTheme.SPACE_XS }) {
      Text(title)
        .fontSize(AppTheme.FONT_TITLE)
        .fontWeight(AppTheme.WEIGHT_MEDIUM)
        .fontColor(AppTheme.TEXT_PRIMARY)
      Blank()
      Text(value)
        .fontSize(AppTheme.FONT_HEADING)
        .fontWeight(AppTheme.WEIGHT_BOLD)
        .fontColor(AppTheme.ACCENT)
      Text(unit)
        .fontSize(AppTheme.FONT_CAPTION)
        .fontColor(AppTheme.TEXT_TERTIARY)
        .padding({ bottom: 2 })
    }
    .width('100%')
    .alignItems(VerticalAlign.Bottom)
  }

  @Builder
  caffeineCard() {
    Column({ space: AppTheme.SPACE_MD }) {
      this.intakeCardHeader($r('app.string.coffeeLogCaffeine'),
        `${Math.round(this.caffeineMg)}`, 'mg')
      Row({ space: AppTheme.SPACE_MD }) {
        this.stepButton($r('sys.symbol.minus'), this.caffeineMg > CoffeeLogRules.CAFFEINE_MIN, -15)
        Text($r('app.string.coffeeLogCaffeineHint'))
          .fontSize(AppTheme.FONT_TINY)
          .fontColor(AppTheme.TEXT_TERTIARY)
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
        this.stepButton($r('sys.symbol.plus'), this.caffeineMg < CoffeeLogRules.CAFFEINE_MAX, 15)
      }
      .width('100%')

      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(CoffeeLogRules.CAFFEINE_PRESETS, (value: number) => {
          this.presetChip(PRESET_CAFFEINE, value)
        }, (value: number) => `caffeine-${value}`)
      }
      .width('100%')
      .margin({ bottom: -AppTheme.SPACE_SM })

      Slider({
        value: this.caffeineMg,
        min: CoffeeLogRules.CAFFEINE_MIN,
        max: CoffeeLogRules.CAFFEINE_MAX,
        step: 1,
        style: SliderStyle.OutSet
      })
        .width('100%')
        .selectedColor(AppTheme.ACCENT)
        .trackColor(AppTheme.GAUGE_TRACK)
        .blockColor(AppTheme.ACCENT)
        .onChange((value: number) => {
          this.caffeineMg = Math.round(value);
        })

      Text($r('app.string.coffeeLogReference',
        CoffeeLogRules.caffeineReference(this.category), 'mg'))
        .fontSize(AppTheme.FONT_TINY)
        .fontColor(AppTheme.TEXT_TERTIARY)
        .width('100%')
    }
    .width('100%')
    .padding(AppTheme.CARD_PADDING)
    .backgroundColor(AppTheme.CARD_BG)
    .borderRadius(AppTheme.CARD_RADIUS)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  sugarCard() {
    Column({ space: AppTheme.SPACE_MD }) {
      this.intakeCardHeader($r('app.string.coffeeLogSugar'),
        `${Math.round(this.sugarG)}`, 'g')

      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(CoffeeLogRules.SUGAR_PRESETS, (value: number) => {
          this.presetChip(PRESET_SUGAR, value)
        }, (value: number) => `sugar-${value}`)
      }
      .width('100%')
      .margin({ bottom: -AppTheme.SPACE_SM })

      Slider({
        value: this.sugarG,
        min: 0,
        max: CoffeeLogRules.SUGAR_MAX,
        step: 1,
        style: SliderStyle.OutSet
      })
        .width('100%')
        .selectedColor(AppTheme.ACCENT)
        .trackColor(AppTheme.GAUGE_TRACK)
        .blockColor(AppTheme.ACCENT)
        .onChange((value: number) => {
          this.sugarG = Math.round(value);
        })

      Text($r('app.string.coffeeLogSugarHint'))
        .fontSize(AppTheme.FONT_TINY)
        .fontColor(AppTheme.TEXT_TERTIARY)
        .width('100%')
    }
    .width('100%')
    .padding(AppTheme.CARD_PADDING)
    .backgroundColor(AppTheme.CARD_BG)
    .borderRadius(AppTheme.CARD_RADIUS)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  caloriesCard() {
    Column({ space: AppTheme.SPACE_MD }) {
      this.intakeCardHeader($r('app.string.coffeeLogCalories'),
        `${Math.round(this.caloriesKcal)}`, 'kcal')

      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(CoffeeLogRules.CALORIE_PRESETS, (value: number) => {
          this.presetChip(PRESET_CALORIES, value)
        }, (value: number) => `calorie-${value}`)
      }
      .width('100%')
      .margin({ bottom: -AppTheme.SPACE_SM })

      Slider({
        value: this.caloriesKcal,
        min: 0,
        max: CoffeeLogRules.CALORIES_MAX,
        step: 1,
        style: SliderStyle.OutSet
      })
        .width('100%')
        .selectedColor(AppTheme.ACCENT)
        .trackColor(AppTheme.GAUGE_TRACK)
        .blockColor(AppTheme.ACCENT)
        .onChange((value: number) => {
          this.caloriesKcal = Math.round(value);
        })

      Text($r('app.string.coffeeLogReference',
        CoffeeLogRules.caloriesReference(this.category), 'kcal'))
        .fontSize(AppTheme.FONT_TINY)
        .fontColor(AppTheme.TEXT_TERTIARY)
        .width('100%')
    }
    .width('100%')
    .padding(AppTheme.CARD_PADDING)
    .backgroundColor(AppTheme.CARD_BG)
    .borderRadius(AppTheme.CARD_RADIUS)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  timeCard() {
    Column({ space: AppTheme.SPACE_MD }) {
      Text($r('app.string.coffeeLogTimeSection'))
        .fontSize(AppTheme.FONT_TITLE)
        .fontWeight(AppTheme.WEIGHT_MEDIUM)
        .fontColor(AppTheme.TEXT_PRIMARY)
        .width('100%')

      Row({ space: AppTheme.SPACE_MD }) {
        Stack() {
          SymbolGlyph($r('sys.symbol.clock'))
            .fontSize(AppTheme.ICON_MD)
            .fontColor([AppTheme.ACCENT])
        }
        .width(AppTheme.BEAN_THUMB_SIZE)
        .height(AppTheme.BEAN_THUMB_SIZE)
        .borderRadius(AppTheme.ROW_RADIUS)
        .backgroundColor(AppTheme.ACCENT_SOFT)

        Column({ space: 2 }) {
          Row({ space: AppTheme.SPACE_XS }) {
            Text($r('app.string.dateMonthDay', this.dateParts()[1], this.dateParts()[2]))
              .fontSize(AppTheme.FONT_TITLE)
              .fontWeight(AppTheme.WEIGHT_MEDIUM)
              .fontColor(AppTheme.TEXT_PRIMARY)
            Text($r('app.string.weekPrefix'))
              .fontSize(AppTheme.FONT_CAPTION)
              .fontColor(AppTheme.TEXT_TERTIARY)
            Text(this.weekdayLabel())
              .fontSize(AppTheme.FONT_CAPTION)
              .fontColor(AppTheme.TEXT_TERTIARY)
          }
          .onClick(() => {
            this.openDatePicker();
          })
          Row({ space: AppTheme.SPACE_XS }) {
            Text(this.timeSuffix())
              .fontSize(AppTheme.FONT_CAPTION)
              .fontColor(AppTheme.TEXT_TERTIARY)
            Text(`${this.timeHour12()}:${this.timeMinuteText()}`)
              .fontSize(AppTheme.FONT_CAPTION)
              .fontColor(AppTheme.TEXT_TERTIARY)
          }
          .onClick(() => {
            this.openTimePicker();
          })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        SymbolGlyph($r('sys.symbol.calendar'))
          .fontSize(AppTheme.ICON_MD)
          .fontColor([AppTheme.TEXT_SECONDARY])
          .onClick(() => {
            this.openDatePicker();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      TextInput({ text: this.drinkName, placeholder: $r('app.string.coffeeLogDrinkHint') })
        .height(AppTheme.FIELD_HEIGHT)
        .width('100%')
        .fontSize(AppTheme.FONT_BODY)
        .fontColor(AppTheme.TEXT_PRIMARY)
        .placeholderColor(AppTheme.TEXT_TERTIARY)
        .caretColor(AppTheme.ACCENT)
        .backgroundColor(AppTheme.GAUGE_TRACK)
        .borderRadius(AppTheme.SPACE_MD)
        .padding({ left: AppTheme.SPACE_MD, right: AppTheme.SPACE_MD })
        .onChange((text: string) => {
          this.drinkName = text;
        })
    }
    .width('100%')
    .padding(AppTheme.CARD_PADDING)
    .backgroundColor(AppTheme.CARD_BG)
    .borderRadius(AppTheme.CARD_RADIUS)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  categoryCard() {
    Column({ space: AppTheme.SPACE_MD }) {
      Text($r('app.string.coffeeLogCategorySection'))
        .fontSize(AppTheme.FONT_TITLE)
        .fontWeight(AppTheme.WEIGHT_MEDIUM)
        .fontColor(AppTheme.TEXT_PRIMARY)
        .width('100%')

      Grid() {
        ForEach(this.categories, (value: number) => {
          GridItem() {
            this.categoryChip(value)
          }
        }, (value: number) => `category-${value}`)
      }
      .columnsTemplate('1fr 1fr 1fr 1fr')
      .columnsGap(AppTheme.SPACE_SM)
      .rowsGap(AppTheme.SPACE_SM)
      .width('100%')
      .height(2 * AppTheme.CONTROL_TILE_HEIGHT + AppTheme.SPACE_SM)

      Row({ space: AppTheme.SPACE_SM }) {
        Text($r('app.string.coffeeLogCapacity'))
          .fontSize(AppTheme.FONT_BODY)
          .fontColor(AppTheme.TEXT_PRIMARY)
          .layoutWeight(1)
        TextInput({ text: this.volumeText, placeholder: '300' })
          .type(InputType.NUMBER_DECIMAL)
          .height(AppTheme.FIELD_HEIGHT)
          .width(96)
          .fontSize(AppTheme.FONT_BODY)
          .fontColor(AppTheme.TEXT_PRIMARY)
          .placeholderColor(AppTheme.TEXT_TERTIARY)
          .caretColor(AppTheme.ACCENT)
          .backgroundColor(AppTheme.GAUGE_TRACK)
          .borderRadius(AppTheme.SPACE_MD)
          .padding({ left: AppTheme.SPACE_MD, right: AppTheme.SPACE_MD })
          .onChange((text: string) => {
            this.volumeText = text;
          })
        Row() {
          Text($r('app.string.volumeMlUnit'))
            .fontSize(AppTheme.FONT_CAPTION)
            .fontColor(this.volumeUnit === VolumeUnit.ML ? AppTheme.ON_ACCENT : AppTheme.TEXT_SECONDARY)
            .height(36)
            .padding({ left: AppTheme.SPACE_MD, right: AppTheme.SPACE_MD })
            .backgroundColor(this.volumeUnit === VolumeUnit.ML ? AppTheme.ACCENT : Color.Transparent)
            .borderRadius(18)
            .textAlign(TextAlign.Center)
            .onClick(() => {
              this.switchVolumeUnit(VolumeUnit.ML);
            })
          Text($r('app.string.volumeOzUnit'))
            .fontSize(AppTheme.FONT_CAPTION)
            .fontColor(this.volumeUnit === VolumeUnit.OZ ? AppTheme.ON_ACCENT : AppTheme.TEXT_SECONDARY)
            .height(36)
            .padding({ left: AppTheme.SPACE_MD, right: AppTheme.SPACE_MD })
            .backgroundColor(this.volumeUnit === VolumeUnit.OZ ? AppTheme.ACCENT : Color.Transparent)
            .borderRadius(18)
            .textAlign(TextAlign.Center)
            .onClick(() => {
              this.switchVolumeUnit(VolumeUnit.OZ);
            })
        }
        .padding(2)
        .backgroundColor(AppTheme.GAUGE_TRACK)
        .borderRadius(20)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: AppTheme.SPACE_SM }) {
        Row({ space: AppTheme.SPACE_XS }) {
          SymbolGlyph($r('sys.symbol.snowflake'))
            .fontSize(AppTheme.ICON_SM)
            .fontColor([this.temperature === DrinkTemperature.ICED ? AppTheme.ACCENT : AppTheme.TEXT_SECONDARY])
          Text($r('app.string.coffeeLogIced'))
            .fontSize(AppTheme.FONT_BODY)
            .fontColor(this.temperature === DrinkTemperature.ICED ? AppTheme.ACCENT : AppTheme.TEXT_SECONDARY)
        }
        .layoutWeight(1)
        .height(AppTheme.FIELD_HEIGHT)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(this.temperature === DrinkTemperature.ICED ? AppTheme.ACCENT_SOFT : AppTheme.GAUGE_TRACK)
        .borderRadius(AppTheme.ROW_RADIUS)
        .border({
          width: this.temperature === DrinkTemperature.ICED ? 1 : 0,
          color: AppTheme.ACCENT
        })
        .onClick(() => {
          this.temperature = DrinkTemperature.ICED;
        })

        Row({ space: AppTheme.SPACE_XS }) {
          SymbolGlyph($r('sys.symbol.flame'))
            .fontSize(AppTheme.ICON_SM)
            .fontColor([this.temperature === DrinkTemperature.HOT ? AppTheme.ACCENT : AppTheme.TEXT_SECONDARY])
          Text($r('app.string.coffeeLogHot'))
            .fontSize(AppTheme.FONT_BODY)
            .fontColor(this.temperature === DrinkTemperature.HOT ? AppTheme.ACCENT : AppTheme.TEXT_SECONDARY)
        }
        .layoutWeight(1)
        .height(AppTheme.FIELD_HEIGHT)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(this.temperature === DrinkTemperature.HOT ? AppTheme.ACCENT_SOFT : AppTheme.GAUGE_TRACK)
        .borderRadius(AppTheme.ROW_RADIUS)
        .border({
          width: this.temperature === DrinkTemperature.HOT ? 1 : 0,
          color: AppTheme.ACCENT
        })
        .onClick(() => {
          this.temperature = DrinkTemperature.HOT;
        })
      }
      .width('100%')
    }
    .width('100%')
    .padding(AppTheme.CARD_PADDING)
    .backgroundColor(AppTheme.CARD_BG)
    .borderRadius(AppTheme.CARD_RADIUS)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  ratingRow() {
    Row({ space: AppTheme.SPACE_SM }) {
      Text($r('app.string.coffeeLogRating'))
        .fontSize(AppTheme.FONT_BODY)
        .fontColor(AppTheme.TEXT_PRIMARY)
        .layoutWeight(1)
      ForEach([1, 2, 3, 4, 5], (value: number) => {
        Stack() {
          SymbolGlyph(value <= this.rating ? $r('sys.symbol.heart_fill') : $r('sys.symbol.heart'))
            .fontSize(AppTheme.ICON_MD)
            .fontColor([value <= this.rating ? AppTheme.ACCENT : AppTheme.TEXT_TERTIARY])
        }
        .width(AppTheme.MIN_TOUCH)
        .height(AppTheme.MIN_TOUCH)
        .onClick(() => {
          this.rating = this.rating === value ? 0 : value;
        })
      }, (value: number) => `rating-${value}`)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  optionalCard() {
    Column({ space: AppTheme.SPACE_MD }) {
      Text($r('app.string.coffeeLogOptional'))
        .fontSize(AppTheme.FONT_TITLE)
        .fontWeight(AppTheme.WEIGHT_MEDIUM)
        .fontColor(AppTheme.TEXT_PRIMARY)
        .width('100%')

      // 关联豆子：沿用剩余扣减，参考图没有这一项但功能需要。
      Column({ space: AppTheme.SPACE_XS }) {
        Row() {
          Text($r('app.string.coffeeLogBeanLink'))
            .fontSize(AppTheme.FONT_CAPTION)
            .fontColor(AppTheme.TEXT_SECONDARY)
            .layoutWeight(1)
          if (this.selectedBean() !== null) {
            Text($r('app.string.beanRemainShort', this.selectedRemain()))
              .fontSize(AppTheme.FONT_TINY)
              .fontColor(AppTheme.TEXT_TERTIARY)
          }
        }
        .width('100%')

        Select(this.beanOptions())
          .selected(this.beanIndex())
          .width('100%')
          .height(AppTheme.FIELD_HEIGHT)
          .font({ size: AppTheme.FONT_BODY })
          .fontColor(AppTheme.TEXT_PRIMARY)
          .backgroundColor(AppTheme.GAUGE_TRACK)
          .borderRadius(AppTheme.SPACE_MD)
          .selectedOptionBgColor(AppTheme.ACCENT_SOFT)
          .selectedOptionFontColor(AppTheme.ACCENT)
          .optionBgColor(AppTheme.CARD_BG)
          .optionFontColor(AppTheme.TEXT_PRIMARY)
          .onSelect((index: number) => {
            this.onBeanSelected(index);
          })

        if (this.selectedBean() !== null) {
          Text($r('app.string.coffeeLogBeanDeduct', CoffeeLogRules.DEFAULT_DOSE_GRAMS))
            .fontSize(AppTheme.FONT_TINY)
            .fontColor(AppTheme.TEXT_TERTIARY)
            .width('100%')
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      Row({ space: AppTheme.SPACE_SM }) {
        Text($r('app.string.coffeeLogCost'))
          .fontSize(AppTheme.FONT_BODY)
          .fontColor(AppTheme.TEXT_PRIMARY)
          .layoutWeight(1)
        TextInput({ text: this.costText, placeholder: '0' })
          .type(InputType.NUMBER_DECIMAL)
          .height(AppTheme.FIELD_HEIGHT)
          .width(120)
          .textAlign(TextAlign.End)
          .fontSize(AppTheme.FONT_BODY)
          .fontColor(AppTheme.TEXT_PRIMARY)
          .placeholderColor(AppTheme.TEXT_TERTIARY)
          .caretColor(AppTheme.ACCENT)
          .backgroundColor(AppTheme.GAUGE_TRACK)
          .borderRadius(AppTheme.SPACE_MD)
          .padding({ left: AppTheme.SPACE_MD, right: AppTheme.SPACE_MD })
          .onChange((text: string) => {
            this.costText = text;
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      this.ratingRow()

      Text($r('app.string.coffeeLogNote'))
        .fontSize(AppTheme.FONT_CAPTION)
        .fontColor(AppTheme.TEXT_SECONDARY)
        .width('100%')

      TextArea({ text: this.note, placeholder: $r('app.string.coffeeLogNoteHint') })
        .height(96)
        .width('100%')
        .fontSize(AppTheme.FONT_BODY)
        .fontColor(AppTheme.TEXT_PRIMARY)
        .placeholderColor(AppTheme.TEXT_TERTIARY)
        .caretColor(AppTheme.ACCENT)
        .backgroundColor(AppTheme.GAUGE_TRACK)
        .borderRadius(AppTheme.SPACE_MD)
        .padding(AppTheme.SPACE_MD)
        .onChange((text: string) => {
          this.note = text;
        })

      Row({ space: AppTheme.SPACE_MD }) {
        Column({ space: 2 }) {
          Text($r('app.string.coffeeLogTemplate'))
            .fontSize(AppTheme.FONT_BODY)
            .fontColor(AppTheme.TEXT_PRIMARY)
          Text($r('app.string.coffeeLogTemplateHint'))
            .fontSize(AppTheme.FONT_TINY)
            .fontColor(AppTheme.TEXT_TERTIARY)
            .maxLines(2)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Toggle({ type: ToggleType.Switch, isOn: this.template })
          .selectedColor(AppTheme.ACCENT)
          .onChange((value: boolean) => {
            this.template = value;
          })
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

  private titleBarOptions(): Record<string, Object> {
    return immersiveTitleBar($r('app.string.coffeeLogTitle'), [
      titleBarAction($r('app.string.coffeeLogTemplate'),
        this.template ? $r('sys.symbol.bookmark_fill') : $r('sys.symbol.bookmark'), () => {
          this.template = !this.template;
        })
    ]);
  }

  build() {
    HdsNavDestination() {
      Stack({ alignContent: Alignment.Bottom }) {
        Scroll() {
          Column({ space: AppTheme.SPACE_MD }) {
            this.timeCard()
            this.categoryCard()
            this.caffeineCard()
            this.sugarCard()
            this.caloriesCard()
            this.optionalCard()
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

        Column() {
          Button($r('app.string.coffeeLogSave'))
            .width('100%')
            .height(AppTheme.RECOMMENDED_TOUCH)
            .fontSize(AppTheme.FONT_TITLE)
            .fontWeight(AppTheme.WEIGHT_MEDIUM)
            .fontColor(AppTheme.ON_ACCENT)
            .backgroundColor(AppTheme.ACCENT)
            .borderRadius(AppTheme.RECOMMENDED_TOUCH / 2)
            .onClick(() => {
              this.saveLog();
            })
        }
        .width('100%')
        .padding({
          left: AppTheme.PAGE_PADDING,
          right: AppTheme.PAGE_PADDING,
          top: AppTheme.SPACE_MD,
          bottom: this.bottomInset() + AppTheme.SPACE_MD
        })
        .backgroundColor(AppTheme.BG)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(AppTheme.BG)
    }
    .titleBar(this.titleBarOptions())
    .titleMode(HdsNavDestinationTitleMode.MINI)
    .systemTransition(NavigationSystemTransitionType.SLIDE_RIGHT)
    .backgroundColor(AppTheme.BG)
  }
}
