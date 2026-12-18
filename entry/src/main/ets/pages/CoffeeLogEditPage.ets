import { HdsNavDestination, HdsNavDestinationTitleMode } from '@kit.UIDesignKit';
import { AppNav } from '../common/AppRoutes';
import { AppTheme } from '../common/AppTheme';
import { immersiveTitleBar, titleBarAction } from '../common/HdsTitleBar';
import { CapsuleFill, GlassCapsule } from '../components/GlassCapsule';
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
import { STICKER_PREFIX_COFFEE, StickerImageService } from '../services/sticker-image';
import { ImageDraft } from '../services/image-draft';

const PRESET_CAFFEINE: number = 0;
const PRESET_SUGAR: number = 1;
const PRESET_CALORIES: number = 2;

const INTAKE_CAFFEINE: number = 0;
const INTAKE_SUGAR: number = 1;
const INTAKE_CALORIES: number = 2;

/** 分段控件统一的内边距（轨道与选中单元之间留出的空隙）。 */
const SEGMENT_INSET: number = 2;
/** 容量单位分段：两个等宽圆形单元；定宽才能给材质层定尺寸。 */
const UNIT_CELL_WIDTH: number = 44;
const UNIT_SEGMENT_WIDTH: number = UNIT_CELL_WIDTH * 2 + SEGMENT_INSET * 2;
const UNIT_SEGMENT_HEIGHT: number = 40;
/** 单元高度（圆形块，上下各留出内边距）。 */
const UNIT_CELL_HEIGHT: number = UNIT_SEGMENT_HEIGHT - SEGMENT_INSET * 2;
/** 冰/热分段单元高度（与容量单位同一套内边距）。 */
const TEMP_CELL_HEIGHT: number = AppTheme.FIELD_HEIGHT - SEGMENT_INSET * 2;
/** 照片贴纸舞台高度；主体 100% 时的基准边长（放大到 140% 仍能放进舞台）。 */
const STICKER_STAGE_HEIGHT: number = 220;
const STICKER_BASE_SIZE: number = 150;

/**
 * 添加咖啡记录（二级页面）。
 *
 * 参考图结构：照片贴纸 → 时间与名称 → 品类与规格 → 咖啡/糖/热量 → 可选信息。
 * 照片选完后自动抓主体抠成透明 PNG，只存沙箱路径；列表与月历直接复用这张贴纸。
 * 杯型为手动容量并支持 ml/oz；咖啡因 / 糖 / 热量仍由用户手动调整。
 */
@Component
export struct CoffeeLogEditPage {
  @Prop initialBeanId: string = '';
  @Prop initialLogId: string = '';
  @StorageProp('safeAreaBottomPx') safeAreaBottomPx: number = 0;
  @State private date: string = '';
  @State private timeText: string = '';
  @State private drinkName: string = '';
  @State private category: number = CoffeeCategory.LATTE;
  @State private volumeText: string = '300';
  @State private volumeUnit: number = VolumeUnit.ML;
  @State private temperature: number = DrinkTemperature.HOT;
  /** 冰/热轨道实测宽度：滑块要按一半宽度平移。 */
  @State private tempTrackWidth: number = 0;
  @State private caffeineMg: number = 75;
  @State private sugarG: number = 0;
  @State private caloriesKcal: number = 190;
  @State private costText: string = '';
  @State private rating: number = 0;
  @State private note: string = '';
  @State private template: boolean = false;
  /** 照片贴纸：沙箱路径（抠图后为透明 PNG）与主体大小倍率。 */
  @State private imageUri: string = '';
  @State private imageScale: number = 1;
  @State private cuttingOut: boolean = false;
  /** 新建记录的 id 在选图前就确定，图片文件名复用同一个 id。 */
  private draftId: string = CoffeeLogVM.newId();
  /** 本次新选/新抠的草稿图由它统一持有；已保存旧图由 VM 统一删除。 */
  private imageDraft: ImageDraft = new ImageDraft();
  private picking: boolean = false;
  private saving: boolean = false;
  private left: boolean = false;
  /** 页面内的图片操作代次：移除、重选、离页后让迟到的异步结果失效。 */
  private opSeq: number = 0;
  @State private beans: Bean[] = [];
  @State private selectedBeanId: string = '';
  @State private doseText: string = CoffeeLogRules.DEFAULT_DOSE_GRAMS.toString();
  /** 编辑模式下的原始关联豆、名称快照与豆量，用于保留已删除豆子的历史信息与可用余量。 */
  private originalBeanId: string = '';
  private originalBeanName: string = '';
  private originalDoseGrams: number = 0;
  /** 容量以原始 ml 为唯一值；切换单位只改展示，用户手改数字后才重新换算。 */
  private volumeMl: number = 300;
  private volumeDirty: boolean = false;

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
    this.left = false;
    this.date = CoffeeLogVM.today();
    const now: Date = new Date();
    this.timeText = `${this.pad(now.getHours())}:${this.pad(now.getMinutes())}`;
    this.refreshBeans();
    if (this.initialLogId.length > 0) {
      const log: CoffeeLog | null = CoffeeLogVM.find(this.initialLogId);
      if (log !== null) {
        this.loadLog(log);
        return;
      }
      this.toast($r('app.string.coffeeLogMissing'));
      AppNav.back();
      return;
    }
    if (this.initialBeanId.length > 0) {
      this.selectedBeanId = this.initialBeanId;
      this.refreshBeans();
    }
    this.syncDose();
  }

  aboutToDisappear(): void {
    this.left = true;
    this.opSeq++;
    this.cuttingOut = false;
    // 取消编辑时只清理本次草稿，不碰已入库的旧图；提交中由 saving() 锁住，
    // 等 settle() 决定释放所有权还是清理。
    this.imageDraft.dispose();
  }

  private isEditing(): boolean {
    return this.initialLogId.length > 0;
  }

  private plainNumber(value: number): string {
    if (!Number.isFinite(value) || value <= 0) {
      return '';
    }
    return `${value}`;
  }

  private gramsText(value: number): string {
    if (!Number.isFinite(value)) {
      return '0';
    }
    const rounded: number = Math.round(value * 1000000) / 1000000;
    return `${rounded}`;
  }

  private loadLog(log: CoffeeLog): void {
    this.date = log.date.length > 0 ? log.date : CoffeeLogVM.today();
    if (log.time.length > 0) {
      this.timeText = log.time;
    }
    this.drinkName = log.drinkName;
    if (log.category >= 0) {
      this.category = log.category;
    }
    const displayVolume: number = CoffeeLogRules.toDisplayVolume(log.volumeMl, log.volumeUnit);
    this.volumeMl = Math.max(0, log.volumeMl);
    this.volumeDirty = false;
    this.volumeUnit = log.volumeUnit;
    this.volumeText = displayVolume > 0 ? `${displayVolume}` : '';
    this.temperature = log.temperature;
    this.caffeineMg = log.caffeineMg;
    this.sugarG = log.sugarG;
    this.caloriesKcal = log.caloriesKcal;
    this.costText = this.plainNumber(log.cost);
    this.rating = log.rating;
    this.note = log.note;
    this.template = log.template;
    this.imageUri = log.imageUri;
    this.imageScale = CoffeeLogRules.clampStickerScale(log.imageScale);
    this.selectedBeanId = log.beanId;
    this.originalBeanId = log.beanId;
    this.originalBeanName = log.beanName;
    this.originalDoseGrams = log.doseGrams;
    this.refreshBeans();
    if (log.doseGrams > 0) {
      this.doseText = `${log.doseGrams}`;
    } else {
      this.syncDose();
    }
  }

  private refreshBeans(): void {
    // 不清空 selectedBeanId：已删除豆子的原关联、名称与豆量要保留，只有用户主动选择才解除/换豆。
    this.beans = BeanVM.beans();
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

  private ownerId(): string {
    return this.isEditing() ? this.initialLogId : this.draftId;
  }

  private async pickImage(): Promise<void> {
    if (this.cuttingOut || this.picking || this.saving || this.left) {
      return;
    }
    this.picking = true;
    const seq: number = ++this.opSeq;
    const pickToken: number = this.imageDraft.begin();
    let original: string | null = null;
    try {
      original = await StickerImageService.pick(STICKER_PREFIX_COFFEE, this.ownerId());
    } catch (error) {
      original = null;
    }
    this.picking = false;
    if (original === null) {
      if (seq === this.opSeq && !this.left) {
        this.toast($r('app.string.coffeeLogPhotoNotSelected'));
      }
      return;
    }
    // 只有本次 begin() 对应且未过期的新文件才会被接管；过期文件由 ImageDraft 自动清掉。
    const accepted: boolean = this.imageDraft.accept(pickToken, original);
    if (!accepted || seq !== this.opSeq || this.left) {
      return;
    }
    this.cuttingOut = true;
    this.imageUri = original;
    const cutToken: number = this.imageDraft.begin();
    let cutout: string | null = null;
    try {
      cutout = await StickerImageService.cutout(original, STICKER_PREFIX_COFFEE, this.ownerId());
    } catch (error) {
      cutout = null;
    }
    if (cutout === null) {
      if (seq === this.opSeq && !this.left) {
        this.cuttingOut = false;
        this.toast($r('app.string.coffeeLogPhotoCutoutFailed'));
      }
      return;
    }
    // 无论是否迟到都交给 accept：过期令牌会被 ImageDraft 清掉输出文件。
    const cutAccepted: boolean = this.imageDraft.accept(cutToken, cutout);
    if (seq !== this.opSeq || this.left) {
      return;
    }
    this.cuttingOut = false;
    if (cutAccepted) {
      this.imageUri = cutout;
    }
  }

  private removeImage(): void {
    if (this.saving || this.left) {
      return;
    }
    this.opSeq++;
    this.imageDraft.clear();
    this.cuttingOut = false;
    this.imageUri = '';
    this.imageScale = 1;
  }

  private stickerCutout(): boolean {
    return StickerImageService.isCutout(this.imageUri);
  }

  private stickerPercent(): number {
    return Math.round(this.imageScale * 100);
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

  /** 单位分段里选中块的下标（ml 在左、oz 在右）。 */
  private unitIndex(): number {
    return this.volumeUnit === VolumeUnit.ML ? 0 : 1;
  }

  /** 冰/热分段里选中块的下标（冰在左、热在右）。 */
  private tempIndex(): number {
    return this.temperature === DrinkTemperature.ICED ? 0 : 1;
  }

  /** 冰/热单元宽度：轨道宽度减去两侧内边距后二等分。 */
  private tempCellWidth(): number {
    const inner: number = this.tempTrackWidth - SEGMENT_INSET * 2;
    return inner > 0 ? inner / 2 : 0;
  }

  private selectTemperature(value: number): void {
    if (this.temperature === value) {
      return;
    }
    this.getUIContext().animateTo({ duration: 200, curve: Curve.EaseOut }, () => {
      this.temperature = value;
    });
  }

  private effectiveVolumeMl(): number {
    if (this.volumeDirty) {
      return CoffeeLogRules.toMl(this.volumeValue(), this.volumeUnit);
    }
    return Math.max(0, this.volumeMl);
  }

  private onVolumeTextChanged(text: string): void {
    this.volumeText = text;
    const display: number = CoffeeLogRules.toDisplayVolume(this.volumeMl, this.volumeUnit);
    const typed: number = Number(text);
    if (text.length > 0 && !Number.isNaN(typed) && typed === display) {
      this.volumeDirty = false;
    } else {
      this.volumeDirty = true;
    }
  }

  private switchVolumeUnit(unit: number): void {
    if (unit === this.volumeUnit || this.saving || this.left) {
      return;
    }
    // 先保留当前原始 ml，再只改展示；来回切换不会经历 300 → 10.1oz → 299 的舍入损失。
    const ml: number = this.effectiveVolumeMl();
    this.volumeMl = ml;
    this.volumeDirty = false;
    // 选中滑块滑动 + 数值换算一起补间。
    this.getUIContext().animateTo({ duration: 200, curve: Curve.EaseOut }, () => {
      this.volumeUnit = unit;
      this.volumeText = `${CoffeeLogRules.toDisplayVolume(ml, unit)}`;
    });
  }

  private setIntake(kind: number, value: number): void {
    const next: number = Math.max(this.intakeMin(kind), Math.min(this.intakeMax(kind), Math.round(value)));
    if (kind === INTAKE_CAFFEINE) {
      this.caffeineMg = next;
    } else if (kind === INTAKE_SUGAR) {
      this.sugarG = next;
    } else {
      this.caloriesKcal = next;
    }
  }

  private intakeMin(kind: number): number {
    return kind === INTAKE_CAFFEINE ? CoffeeLogRules.CAFFEINE_MIN : 0;
  }

  private intakeMax(kind: number): number {
    if (kind === INTAKE_CAFFEINE) {
      return CoffeeLogRules.CAFFEINE_MAX;
    }
    return kind === INTAKE_SUGAR ? CoffeeLogRules.SUGAR_MAX : CoffeeLogRules.CALORIES_MAX;
  }

  /** 步进档位：咖啡因 15mg、糖 5g、热量 25kcal。 */
  private intakeStepSize(kind: number): number {
    if (kind === INTAKE_CAFFEINE) {
      return 15;
    }
    return kind === INTAKE_SUGAR ? 5 : 25;
  }

  private canStep(kind: number, delta: number): boolean {
    const value: number = this.intakeValue(kind);
    return delta < 0 ? value > this.intakeMin(kind) : value < this.intakeMax(kind);
  }

  private intakePresets(kind: number): number[] {
    if (kind === INTAKE_CAFFEINE) {
      return CoffeeLogRules.CAFFEINE_PRESETS;
    }
    return kind === INTAKE_SUGAR ? CoffeeLogRules.SUGAR_PRESETS : CoffeeLogRules.CALORIE_PRESETS;
  }

  private intakePresetKind(kind: number): number {
    if (kind === INTAKE_CAFFEINE) {
      return PRESET_CAFFEINE;
    }
    return kind === INTAKE_SUGAR ? PRESET_SUGAR : PRESET_CALORIES;
  }

  private intakeTitle(kind: number): Resource {
    if (kind === INTAKE_CAFFEINE) {
      return $r('app.string.coffeeLogCaffeine');
    }
    return kind === INTAKE_SUGAR ? $r('app.string.coffeeLogSugar') : $r('app.string.coffeeLogCalories');
  }

  /** 提示行：咖啡因/热量给当前品类的参考值，糖量给操作提示。 */
  private intakeHint(kind: number): Resource {
    if (kind === INTAKE_SUGAR) {
      return $r('app.string.coffeeLogSugarHint');
    }
    if (kind === INTAKE_CAFFEINE) {
      return $r('app.string.coffeeLogReference', CoffeeLogRules.caffeineReference(this.category), 'mg');
    }
    return $r('app.string.coffeeLogReference', CoffeeLogRules.caloriesReference(this.category), 'kcal');
  }

  /** 摄入量数值必须在 Builder 内读取（参数化 @Builder 按值传递，实参是快照）。 */
  private intakeValue(kind: number): number {
    if (kind === INTAKE_CAFFEINE) {
      return this.caffeineMg;
    }
    if (kind === INTAKE_SUGAR) {
      return this.sugarG;
    }
    return this.caloriesKcal;
  }

  private intakeUnit(kind: number): string {
    if (kind === INTAKE_CAFFEINE) {
      return 'mg';
    }
    if (kind === INTAKE_SUGAR) {
      return 'g';
    }
    return 'kcal';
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
    return bean === null ? 0 : BeanRules.remainOf(bean);
  }

  /** 可用的剩余空间：编辑同一条记录时，原记录占用的豆量会在保存时先退回。 */
  private availableRemain(): number {
    const bean: Bean | null = this.selectedBean();
    if (bean === null) {
      return 0;
    }
    let remain: number = BeanRules.remainOf(bean);
    if (this.isEditing() && bean.id === this.originalBeanId && this.originalDoseGrams > 0) {
      remain = Math.min(bean.grams, remain + this.originalDoseGrams);
    }
    return Math.max(0, remain);
  }

  private doseValue(): number {
    const value: number = Number(this.doseText);
    return Number.isNaN(value) ? 0 : Math.max(0, value);
  }

  private doseRemain(): number {
    return Math.max(0, this.availableRemain() - this.doseValue());
  }

  /** 选中豆子后优先按该豆「萃取参数 · 豆重」预填；编辑同豆时沿用原记录豆量。 */
  private syncDose(): void {
    const bean: Bean | null = this.selectedBean();
    if (bean === null) {
      this.doseText = CoffeeLogRules.DEFAULT_DOSE_GRAMS.toString();
      return;
    }
    const sameAsOriginal: boolean = this.isEditing() && bean.id === this.originalBeanId &&
      this.originalDoseGrams > 0;
    const suggested: number = sameAsOriginal
      ? this.originalDoseGrams
      : (bean.doseGrams > 0 ? bean.doseGrams : CoffeeLogRules.DEFAULT_DOSE_GRAMS);
    const next: number = Math.min(suggested, this.availableRemain());
    this.doseText = this.gramsText(Math.max(0, next));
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
      this.syncDose();
      return;
    }
    if (index - 1 < this.beans.length) {
      this.selectedBeanId = this.beans[index - 1].id;
      this.syncDose();
    }
  }

  private async saveLog(): Promise<void> {
    if (this.saving || this.left) {
      return;
    }
    if (this.cuttingOut || this.picking) {
      this.toast($r('app.string.coffeeLogPhotoCuttingWait'));
      return;
    }
    const volumeMl: number = this.effectiveVolumeMl();
    if (volumeMl <= 0) {
      this.toast($r('app.string.coffeeLogVolumeRequired'));
      return;
    }
    const bean: Bean | null = this.selectedBean();
    const keepHistoricalBean: boolean = bean === null && this.isEditing() &&
      this.selectedBeanId.length > 0 && this.selectedBeanId === this.originalBeanId;
    let beanId: string = '';
    let beanName: string = '';
    let dose: number = 0;
    if (bean !== null) {
      beanId = bean.id;
      beanName = bean.name;
      dose = this.doseValue();
      if (dose <= 0) {
        this.toast($r('app.string.coffeeLogDoseRequired'));
        return;
      }
      if (dose > this.availableRemain() + 1e-6) {
        this.toast($r('app.string.coffeeLogDoseExceeds'));
        return;
      }
    } else if (keepHistoricalBean) {
      // 豆子已删除且用户没有主动解除/换豆：保留原关联 id、名称快照与豆量。
      beanId = this.originalBeanId;
      beanName = this.originalBeanName;
      dose = this.originalDoseGrams;
    }
    const drinkName: string = this.drinkName.trim();
    const fallbackName: string = beanName;
    const log: CoffeeLog = new CoffeeLog(
      this.isEditing() ? this.initialLogId : this.draftId,
      this.date,
      beanId,
      beanName,
      dose,
      Math.max(0, this.caffeineMg),
      Math.max(0, this.sugarG),
      Math.max(0, this.caloriesKcal),
      this.timeText,
      drinkName.length > 0 ? drinkName : fallbackName,
      this.category,
      volumeMl,
      this.volumeUnit,
      this.temperature,
      this.costValue(),
      this.rating,
      this.note.trim(),
      this.template,
      this.imageUri,
      CoffeeLogRules.clampStickerScale(this.imageScale)
    );
    this.saving = true;
    this.imageDraft.saving();
    let ok: boolean = false;
    try {
      if (this.isEditing()) {
        ok = await CoffeeLogVM.update(log);
      } else {
        ok = await CoffeeLogVM.add(log);
      }
    } catch (error) {
      ok = false;
    }
    if (ok) {
      // 持久化成功：草稿所有权交给已保存记录，旧图由 VM 统一清理。
      this.imageDraft.settle(true);
      this.saving = false;
      if (this.left) {
        return;
      }
      this.toast(this.isEditing() ? $r('app.string.coffeeLogUpdated') : $r('app.string.coffeeLogSaved'));
      AppNav.back();
      return;
    }
    // 失败：保留草稿与原图可重试；若此时已离页，settle(false) 交给 ImageDraft 清理。
    this.imageDraft.settle(false);
    this.saving = false;
    if (this.left) {
      return;
    }
    this.toast($r('app.string.globalErrorMessage'));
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
      .fontColor(this.isPreset(kind, value) ? AppTheme.ACCENT : AppTheme.TEXT_SECONDARY)
      .fontWeight(this.isPreset(kind, value) ? AppTheme.WEIGHT_MEDIUM : AppTheme.WEIGHT_REGULAR)
      .height(32)
      .padding({ left: AppTheme.SPACE_MD, right: AppTheme.SPACE_MD })
      .backgroundColor(this.isPreset(kind, value) ? AppTheme.ACCENT_SOFT : AppTheme.GAUGE_TRACK)
      .borderRadius(16)
      .border({
        width: this.isPreset(kind, value) ? 1 : 0,
        color: AppTheme.ACCENT
      })
      .margin({ right: AppTheme.SPACE_SM, bottom: AppTheme.SPACE_SM })
      .textAlign(TextAlign.Center)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: AppTheme.PRESS_SCALE })
      .onClick(() => {
        this.selectPreset(kind, value);
      })
  }

  @Builder
  stepButton(kind: number, delta: number) {
    Stack() {
      SymbolGlyph(delta < 0 ? $r('sys.symbol.minus') : $r('sys.symbol.plus'))
        .fontSize(AppTheme.ICON_MD)
        .fontColor([this.canStep(kind, delta) ? AppTheme.TEXT_PRIMARY : AppTheme.TEXT_TERTIARY])
    }
    .width(AppTheme.MIN_TOUCH)
    .height(AppTheme.MIN_TOUCH)
    .borderRadius(AppTheme.MIN_TOUCH / 2)
    .backgroundColor(AppTheme.GAUGE_TRACK)
    .opacity(this.canStep(kind, delta) ? 1 : 0.4)
    .enabled(this.canStep(kind, delta))
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: AppTheme.PRESS_SCALE })
    .onClick(() => {
      if (this.canStep(kind, delta)) {
        this.setIntake(kind, this.intakeValue(kind) + delta);
      }
    })
  }

  /** 三张摄入卡共用的标题行：左侧标题，右侧当前数值 + 单位。 */
  @Builder
  intakeCardHeader(kind: number) {
    Row({ space: AppTheme.SPACE_XS }) {
      Text(this.intakeTitle(kind))
        .fontSize(AppTheme.FONT_TITLE)
        .fontWeight(AppTheme.WEIGHT_MEDIUM)
        .fontColor(AppTheme.TEXT_PRIMARY)
      Blank()
      Text(`${Math.round(this.intakeValue(kind))}`)
        .fontSize(AppTheme.FONT_DISPLAY)
        .fontWeight(AppTheme.WEIGHT_BOLD)
        .fontColor(AppTheme.ACCENT)
      Text(this.intakeUnit(kind))
        .fontSize(AppTheme.FONT_CAPTION)
        .fontColor(AppTheme.TEXT_TERTIARY)
        .padding({ bottom: AppTheme.SPACE_XS })
    }
    .width('100%')
    .alignItems(VerticalAlign.Bottom)
  }

  /** 步进 + 滑块：三张卡片同构，滑块左右各一个步进按钮。 */
  @Builder
  intakeSliderRow(kind: number) {
    Row({ space: AppTheme.SPACE_SM }) {
      this.stepButton(kind, -this.intakeStepSize(kind))
      Slider({
        value: this.intakeValue(kind),
        min: this.intakeMin(kind),
        max: this.intakeMax(kind),
        step: 1,
        style: SliderStyle.OutSet
      })
        .layoutWeight(1)
        .selectedColor(AppTheme.ACCENT)
        .trackColor(AppTheme.GAUGE_TRACK)
        .blockColor(AppTheme.ACCENT)
        .onChange((value: number) => {
          this.setIntake(kind, Math.round(value));
        })
      this.stepButton(kind, this.intakeStepSize(kind))
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  intakeCard(kind: number) {
    Column({ space: AppTheme.SPACE_MD }) {
      this.intakeCardHeader(kind)
      this.intakeSliderRow(kind)

      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.intakePresets(kind), (value: number) => {
          this.presetChip(this.intakePresetKind(kind), value)
        }, (value: number) => `preset-${kind}-${value}`)
      }
      .width('100%')
      .margin({ bottom: -AppTheme.SPACE_SM })

      Text(this.intakeHint(kind))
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
  photoCard() {
    Column({ space: AppTheme.SPACE_MD }) {
      Row({ space: AppTheme.SPACE_XS }) {
        Text($r('app.string.coffeeLogPhotoSection'))
          .fontSize(AppTheme.FONT_TITLE)
          .fontWeight(AppTheme.WEIGHT_MEDIUM)
          .fontColor(AppTheme.TEXT_PRIMARY)
        Blank()
        if (this.imageUri.length > 0 && this.stickerCutout()) {
          Text($r('app.string.coffeeLogPhotoCutoutTag'))
            .fontSize(AppTheme.FONT_TINY)
            .fontColor(AppTheme.ACCENT)
            .padding({ left: AppTheme.SPACE_SM, right: AppTheme.SPACE_SM, top: 2, bottom: 2 })
            .backgroundColor(AppTheme.ACCENT_SOFT)
            .borderRadius(AppTheme.SPACE_SM)
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.imageUri.length > 0) {
        Stack({ alignContent: Alignment.Center }) {
          if (this.stickerCutout()) {
            Image(this.imageUri)
              .width(STICKER_BASE_SIZE * this.imageScale)
              .height(STICKER_BASE_SIZE * this.imageScale)
              .objectFit(ImageFit.Contain)
              .accessibilityText($r('app.string.coffeeLogPhotoSection'))
          } else {
            Image(this.imageUri)
              .width('100%')
              .height('100%')
              .objectFit(ImageFit.Cover)
              .visibility(this.cuttingOut ? Visibility.Hidden : Visibility.Visible)
              .accessibilityText($r('app.string.coffeeLogPhotoSection'))
          }
          if (this.cuttingOut) {
            Column({ space: AppTheme.SPACE_SM }) {
              LoadingProgress()
                .width(AppTheme.ICON_LG)
                .height(AppTheme.ICON_LG)
                .color(AppTheme.ACCENT)
              Text($r('app.string.coffeeLogPhotoCutting'))
                .fontSize(AppTheme.FONT_CAPTION)
                .fontColor(AppTheme.TEXT_SECONDARY)
            }
            .alignItems(HorizontalAlign.Center)
          }
        }
        .width('100%')
        .height(STICKER_STAGE_HEIGHT)
        .backgroundColor(AppTheme.GAUGE_TRACK)
        .borderRadius(AppTheme.ROW_RADIUS)
        .clip(true)

        Row({ space: AppTheme.SPACE_LG }) {
          Blank()
          Text($r('app.string.coffeeLogPhotoChange'))
            .fontSize(AppTheme.FONT_BODY)
            .fontColor(this.cuttingOut ? AppTheme.TEXT_TERTIARY : AppTheme.ACCENT)
            .height(AppTheme.MIN_TOUCH)
            .enabled(!this.cuttingOut)
            .onClick(() => {
              this.pickImage();
            })
          Text($r('app.string.coffeeLogPhotoRemove'))
            .fontSize(AppTheme.FONT_BODY)
            .fontColor(this.cuttingOut ? AppTheme.TEXT_TERTIARY : AppTheme.ERROR)
            .height(AppTheme.MIN_TOUCH)
            .enabled(!this.cuttingOut)
            .onClick(() => {
              this.removeImage();
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Row({ space: AppTheme.SPACE_SM }) {
          Text($r('app.string.coffeeLogPhotoScale'))
            .fontSize(AppTheme.FONT_CAPTION)
            .fontColor(AppTheme.TEXT_SECONDARY)
          Slider({
            value: this.stickerPercent(),
            min: Math.round(CoffeeLogRules.STICKER_SCALE_MIN * 100),
            max: Math.round(CoffeeLogRules.STICKER_SCALE_MAX * 100),
            step: 5,
            style: SliderStyle.OutSet
          })
            .layoutWeight(1)
            .selectedColor(AppTheme.ACCENT)
            .trackColor(AppTheme.GAUGE_TRACK)
            .blockColor(AppTheme.ACCENT)
            .onChange((value: number) => {
              this.imageScale = CoffeeLogRules.clampStickerScale(Math.round(value / 5) * 5 / 100);
            })
          Text(`${this.stickerPercent()}%`)
            .fontSize(AppTheme.FONT_CAPTION)
            .fontColor(AppTheme.TEXT_SECONDARY)
            .width(44)
            .textAlign(TextAlign.End)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      } else {
        Column({ space: AppTheme.SPACE_XS }) {
          SymbolGlyph($r('sys.symbol.camera'))
            .fontSize(AppTheme.ICON_LG)
            .fontColor([AppTheme.ACCENT])
          Text($r('app.string.coffeeLogPhotoUpload'))
            .fontSize(AppTheme.FONT_BODY)
            .fontColor(AppTheme.TEXT_PRIMARY)
          Text($r('app.string.coffeeLogPhotoHint'))
            .fontSize(AppTheme.FONT_TINY)
            .fontColor(AppTheme.TEXT_TERTIARY)
        }
        .width('100%')
        .height(150)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .backgroundColor(AppTheme.GAUGE_TRACK)
        .borderRadius(AppTheme.ROW_RADIUS)
        .accessibilityText($r('app.string.coffeeLogPhotoUpload'))
        .onClick(() => {
          this.pickImage();
        })
      }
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
            this.onVolumeTextChanged(text);
          })
        GlassCapsule({
          fixedWidth: UNIT_SEGMENT_WIDTH,
          capsuleHeight: UNIT_SEGMENT_HEIGHT,
          capsuleRadius: UNIT_SEGMENT_HEIGHT / 2,
          capsuleFill: CapsuleFill.Track
        }) {
          Stack({ alignContent: Alignment.Start }) {
            // 选中滑块：位移由 unitIndex() 决定，切换时 animateTo 平移（同豆仓视图分段）。
            Row()
              .width(UNIT_CELL_WIDTH)
              .height(UNIT_CELL_HEIGHT)
              .borderRadius(UNIT_CELL_HEIGHT / 2)
              .backgroundColor(AppTheme.ACCENT)
              .offset({ x: SEGMENT_INSET + this.unitIndex() * UNIT_CELL_WIDTH })

            Row() {
              Text($r('app.string.volumeMlUnit'))
                .fontSize(AppTheme.FONT_BODY)
                .fontWeight(this.volumeUnit === VolumeUnit.ML ? AppTheme.WEIGHT_MEDIUM : AppTheme.WEIGHT_REGULAR)
                .fontColor(this.volumeUnit === VolumeUnit.ML ? AppTheme.ON_ACCENT : AppTheme.TEXT_SECONDARY)
                .width(UNIT_CELL_WIDTH)
                .height(UNIT_CELL_HEIGHT)
                .textAlign(TextAlign.Center)
                .onClick(() => {
                  this.switchVolumeUnit(VolumeUnit.ML);
                })
              Text($r('app.string.volumeOzUnit'))
                .fontSize(AppTheme.FONT_BODY)
                .fontWeight(this.volumeUnit === VolumeUnit.OZ ? AppTheme.WEIGHT_MEDIUM : AppTheme.WEIGHT_REGULAR)
                .fontColor(this.volumeUnit === VolumeUnit.OZ ? AppTheme.ON_ACCENT : AppTheme.TEXT_SECONDARY)
                .width(UNIT_CELL_WIDTH)
                .height(UNIT_CELL_HEIGHT)
                .textAlign(TextAlign.Center)
                .onClick(() => {
                  this.switchVolumeUnit(VolumeUnit.OZ);
                })
            }
            .padding(SEGMENT_INSET)
          }
          .width('100%')
          .height('100%')
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // 冰 / 热：同一条胶囊轨道里的两个等分单元，选中态是实底圆形块，与容量单位同一种语感。
      GlassCapsule({
        capsuleHeight: AppTheme.FIELD_HEIGHT,
        capsuleRadius: AppTheme.FIELD_HEIGHT / 2,
        capsuleFill: CapsuleFill.Track
      }) {
        Stack({ alignContent: Alignment.Start }) {
          // 选中滑块：宽度取轨道一半，位移按 tempIndex() 平移。
          Row()
            .width(this.tempCellWidth())
            .height(TEMP_CELL_HEIGHT)
            .borderRadius(TEMP_CELL_HEIGHT / 2)
            .backgroundColor(AppTheme.ACCENT)
            .offset({ x: SEGMENT_INSET + this.tempIndex() * this.tempCellWidth() })

          Row() {
            Row({ space: AppTheme.SPACE_XS }) {
              SymbolGlyph($r('sys.symbol.snowflake'))
                .fontSize(AppTheme.ICON_SM)
                .fontColor([this.temperature === DrinkTemperature.ICED ? AppTheme.ON_ACCENT : AppTheme.TEXT_SECONDARY])
              Text($r('app.string.coffeeLogIced'))
                .fontSize(AppTheme.FONT_BODY)
                .fontWeight(this.temperature === DrinkTemperature.ICED ? AppTheme.WEIGHT_MEDIUM : AppTheme.WEIGHT_REGULAR)
                .fontColor(this.temperature === DrinkTemperature.ICED ? AppTheme.ON_ACCENT : AppTheme.TEXT_SECONDARY)
            }
            .layoutWeight(1)
            .height(TEMP_CELL_HEIGHT)
            .justifyContent(FlexAlign.Center)
            .onClick(() => {
              this.selectTemperature(DrinkTemperature.ICED);
            })

            Row({ space: AppTheme.SPACE_XS }) {
              SymbolGlyph($r('sys.symbol.flame'))
                .fontSize(AppTheme.ICON_SM)
                .fontColor([this.temperature === DrinkTemperature.HOT ? AppTheme.ON_ACCENT : AppTheme.TEXT_SECONDARY])
              Text($r('app.string.coffeeLogHot'))
                .fontSize(AppTheme.FONT_BODY)
                .fontWeight(this.temperature === DrinkTemperature.HOT ? AppTheme.WEIGHT_MEDIUM : AppTheme.WEIGHT_REGULAR)
                .fontColor(this.temperature === DrinkTemperature.HOT ? AppTheme.ON_ACCENT : AppTheme.TEXT_SECONDARY)
            }
            .layoutWeight(1)
            .height(TEMP_CELL_HEIGHT)
            .justifyContent(FlexAlign.Center)
            .onClick(() => {
              this.selectTemperature(DrinkTemperature.HOT);
            })
          }
          .width('100%')
          .height('100%')
        }
        .width('100%')
        .height('100%')
        .onAreaChange((oldArea: Area, newArea: Area) => {
          const width: number = Number(newArea.width);
          if (Number.isFinite(width) && width > 0 && width !== this.tempTrackWidth) {
            this.tempTrackWidth = width;
          }
        })
      }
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
            Text($r('app.string.beanRemainShort', this.gramsText(this.selectedRemain())))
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

        if (this.selectedBean() !== null && this.isEditing() &&
          this.selectedBeanId === this.originalBeanId && this.originalDoseGrams > 0) {
          Text($r('app.string.coffeeLogEditRefundHint', this.gramsText(this.originalDoseGrams)))
            .fontSize(AppTheme.FONT_TINY)
            .fontColor(AppTheme.ACCENT)
            .width('100%')
        }

        if (this.selectedBean() !== null) {
          Row({ space: AppTheme.SPACE_SM }) {
            Text($r('app.string.coffeeLogDose'))
              .fontSize(AppTheme.FONT_BODY)
              .fontColor(AppTheme.TEXT_PRIMARY)
              .layoutWeight(1)
            TextInput({ text: this.doseText, placeholder: '18' })
              .type(InputType.NUMBER_DECIMAL)
              .height(AppTheme.FIELD_HEIGHT)
              .width(96)
              .textAlign(TextAlign.End)
              .fontSize(AppTheme.FONT_BODY)
              .fontColor(AppTheme.TEXT_PRIMARY)
              .placeholderColor(AppTheme.TEXT_TERTIARY)
              .caretColor(AppTheme.ACCENT)
              .backgroundColor(AppTheme.GAUGE_TRACK)
              .borderRadius(AppTheme.SPACE_MD)
              .padding({ left: AppTheme.SPACE_MD, right: AppTheme.SPACE_MD })
              .onChange((text: string) => {
                this.doseText = text;
              })
            Text('g')
              .fontSize(AppTheme.FONT_CAPTION)
              .fontColor(AppTheme.TEXT_TERTIARY)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Text($r('app.string.coffeeLogBeanDeduct', this.gramsText(this.doseValue())))
            .fontSize(AppTheme.FONT_TINY)
            .fontColor(AppTheme.TEXT_TERTIARY)
            .width('100%')
          Text($r('app.string.coffeeLogDoseRemain', this.gramsText(this.doseRemain())))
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

  private pageTitle(): Resource {
    return this.isEditing() ? $r('app.string.coffeeLogEditTitle') : $r('app.string.coffeeLogTitle');
  }

  private saveLabel(): Resource {
    return this.isEditing() ? $r('app.string.coffeeLogUpdate') : $r('app.string.coffeeLogSave');
  }

  private titleBarOptions(): Record<string, Object> {
    return immersiveTitleBar(this.pageTitle(), [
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
            this.photoCard()
            this.timeCard()
            this.categoryCard()
            this.intakeCard(INTAKE_CAFFEINE)
            this.intakeCard(INTAKE_SUGAR)
            this.intakeCard(INTAKE_CALORIES)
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
          Button(this.saveLabel())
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
