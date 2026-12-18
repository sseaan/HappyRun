import { HdsNavDestination, HdsNavDestinationTitleMode } from '@kit.UIDesignKit';
import { AppNav } from '../common/AppRoutes';
import { AppTheme } from '../common/AppTheme';
import { immersiveTitleBar, titleBarAction } from '../common/HdsTitleBar';
import {
  Bean,
  BeanCategory,
  BeanComposition,
  BeanRules,
  ProcessType,
  RoastLevel,
  StorageEvent
} from '../domain/bean';
import { BeanVM } from '../viewmodels/BeanVM';
import { BeanImageService } from '../services/bean-image';
import { ImageDraft } from '../services/image-draft';
import { BeanStageBar } from '../components/BeanStageBar';

const OPTION_CATEGORY: number = 0;
const OPTION_COMPOSITION: number = 1;
const OPTION_ROAST: number = 2;
const OPTION_PROCESS: number = 3;
const OPTION_STORAGE_OPENED: number = 4;
const OPTION_STORAGE_REFRIGERATED: number = 5;

const STORAGE_OFF: number = 0;
const STORAGE_ON: number = 1;

const FIELD_NAME: number = 1;
const FIELD_GRAMS: number = 2;
const FIELD_PRICE: number = 3;
const FIELD_ORIGIN: number = 4;
const FIELD_ESTATE: number = 5;
const FIELD_VARIETY: number = 6;
const FIELD_ALTITUDE: number = 7;
const FIELD_CONSUMED: number = 8;
const DAY_REST: number = 0;
const DAY_PEAK: number = 1;
const FIELD_ROASTER: number = 9;
const FIELD_BLEND: number = 10;
const FIELD_DOSE: number = 11;
const FIELD_YIELD: number = 12;
const FIELD_BREW_SECONDS: number = 13;
const FIELD_WATER_TEMP: number = 14;
const FIELD_GRINDER: number = 15;
const FIELD_FLOW: number = 16;

/**
 * 豆子新增 / 编辑表单。
 *
 * 字段顺序与豆仓首页展示顺序一致：基本信息 → 规格与价格（实时算克价）
 * → 萃取参数 → 产地 → 处理与烘焙 → 养豆 / 赏味（实时预览时间条）→ 风味。
 * 作为二级页面（NavDestination）打开；保存走标题栏右侧动作，返回走 HDS 原生返回键。
 */
@Component
export struct BeanEditPage {
  @Prop beanId: string = '';
  @State private draftId: string = BeanVM.newId();
  @State private imageUri: string = '';
  @State private cuttingOut: boolean = false;
  /** 本次编辑中新选/新抠的草稿图集合；已保存旧图由 VM 提交成功后统一清理。 */
  private imageDraft: ImageDraft = new ImageDraft();
  /** 本次选图/抠图操作代次，用于丢弃迟到的异步结果。 */
  private imageEpoch: number = 0;
  private picking: boolean = false;
  private submitting: boolean = false;
  private disposed: boolean = false;
  @State private name: string = '';
  @State private gramsText: string = '';
  @State private consumedText: string = '';
  @State private priceText: string = '';
  @State private origin: string = '';
  @State private roast: number = RoastLevel.MEDIUM;
  @State private estate: string = '';
  @State private processes: number[] = [];
  @State private variety: string = '';
  @State private altitude: string = '';
  @State private roaster: string = '';
  @State private blendComponents: string = '';
  @State private storageOpened: boolean = false;
  @State private storageRefrigerated: boolean = false;
  @State private storageEvents: StorageEvent[] = [];
  @State private roastDate: string = '';
  @State private flavors: string[] = [];
  @State private category: number = BeanCategory.POUR_OVER;
  @State private composition: number = BeanComposition.SOE;
  @State private restDays: number = BeanRules.DEFAULT_REST_DAYS;
  @State private peakDays: number = BeanRules.DEFAULT_PEAK_DAYS;
  @State private doseText: string = '';
  @State private yieldText: string = '';
  @State private brewSecondsText: string = '';
  @State private waterTempText: string = '';
  @State private grinderText: string = '';
  @State private flowText: string = '';
  @State private flavorDraft: string = '';

  private categoryOptions: number[] = [BeanCategory.POUR_OVER, BeanCategory.ESPRESSO];
  private compositionOptions: number[] = [BeanComposition.SOE, BeanComposition.BLEND];
  private roastOptions: number[] = [
    RoastLevel.ULTRA_LIGHT,
    RoastLevel.LIGHT,
    RoastLevel.MEDIUM,
    RoastLevel.MEDIUM_DARK,
    RoastLevel.DARK
  ];
  private processOptions: number[] = [
    ProcessType.WASHED,
    ProcessType.NATURAL,
    ProcessType.HONEY,
    ProcessType.ANAEROBIC,
    ProcessType.OTHER
  ];

  aboutToAppear(): void {
    this.disposed = false;
    if (this.beanId.length > 0) {
      const bean: Bean | null = BeanVM.find(this.beanId);
      if (bean !== null) {
        this.name = bean.name;
        this.gramsText = this.plainNumber(bean.grams);
        this.consumedText = this.plainNumber(Math.max(0, bean.grams - BeanRules.remainOf(bean)));
        this.priceText = this.plainNumber(bean.price);
        this.origin = bean.origin;
        this.roast = bean.roast;
        this.estate = bean.estate;
        this.processes = this.copyNumbers(bean.processes);
        this.variety = bean.variety;
        this.altitude = bean.altitude;
        this.roaster = bean.roaster;
        this.blendComponents = bean.blendComponents;
        this.storageOpened = bean.storageOpened;
        this.storageRefrigerated = bean.storageRefrigerated;
        this.storageEvents = this.copyEvents(bean.storageEvents);
        this.roastDate = bean.roastDate;
        this.flavors = this.copyStrings(bean.flavors);
        this.category = bean.category;
        this.composition = bean.composition;
        this.restDays = this.clampDays(bean.restDays, BeanRules.REST_DAYS_MIN,
          BeanRules.REST_DAYS_MAX, BeanRules.DEFAULT_REST_DAYS);
        this.peakDays = this.clampDays(bean.peakDays, BeanRules.PEAK_DAYS_MIN,
          BeanRules.PEAK_DAYS_MAX, BeanRules.DEFAULT_PEAK_DAYS);
        this.doseText = this.plainNumber(bean.doseGrams);
        this.yieldText = this.plainNumber(bean.yieldGrams);
        this.brewSecondsText = this.plainNumber(bean.extractionSeconds);
        this.waterTempText = this.plainNumber(bean.waterTempC);
        this.grinderText = this.plainNumber(bean.grinderSetting);
        this.flowText = this.plainNumber(bean.flowRate);
        this.imageUri = bean.imageUri;
      }
    }
    if (this.roastDate.length === 0) {
      this.roastDate = BeanRules.todayKey();
    }
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.imageEpoch += 1;
    this.imageDraft.dispose();
  }

  private normalizeNumber(value: number): number {
    if (!Number.isFinite(value)) {
      return 0;
    }
    return Number(value.toPrecision(12));
  }

  private numberText(value: number): string {
    return `${this.normalizeNumber(value)}`;
  }

  private plainNumber(value: number): string {
    if (value <= 0) {
      return '';
    }
    return this.numberText(value);
  }

  private copyNumbers(values: number[]): number[] {
    const result: number[] = [];
    for (let index = 0; index < values.length; index++) {
      result.push(values[index]);
    }
    return result;
  }

  private copyStrings(values: string[]): string[] {
    const result: string[] = [];
    for (let index = 0; index < values.length; index++) {
      result.push(values[index]);
    }
    return result;
  }

  private copyEvents(values: StorageEvent[]): StorageEvent[] {
    const result: StorageEvent[] = [];
    for (let index = 0; index < values.length; index++) {
      result.push(new StorageEvent(values[index].at, values[index].opened, values[index].refrigerated));
    }
    return result;
  }

  private pageTitle(): Resource {
    return this.beanId.length > 0 ? $r('app.string.beanEditTitle') : $r('app.string.beanAddTitle');
  }

  private toast(message: Resource): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message });
    } catch (error) {
      // Toast 属于可选反馈。
    }
  }

  private gramsValue(): number {
    const value: number = Number(this.gramsText);
    return Number.isNaN(value) ? 0 : value;
  }

  private priceValue(): number {
    const value: number = Number(this.priceText);
    return Number.isNaN(value) ? 0 : value;
  }

  /** 选填的萃取参数：空/非法/负数均按 0（未记录）处理。 */
  private optionalNumber(text: string): number {
    if (text.trim().length === 0) {
      return 0;
    }
    const value: number = Number(text);
    return Number.isNaN(value) ? 0 : Math.max(0, value);
  }

  /** 累计已减少克数：留空视为 0，超过整包则截到整包。 */
  private consumedValue(): number {
    if (this.consumedText.trim().length === 0) {
      return 0;
    }
    const value: number = Number(this.consumedText);
    if (Number.isNaN(value)) {
      return 0;
    }
    return Math.max(0, Math.min(this.gramsValue(), value));
  }

  /** 剩余克数由「整包 − 累计已减少」实时换算，不再单独输入。 */
  private remainValue(): number {
    return this.normalizeNumber(Math.max(0, this.gramsValue() - this.consumedValue()));
  }

  private formatGrams(value: number): string {
    return this.numberText(Math.max(0, value));
  }

  private dayValue(kind: number): number {
    return kind === DAY_REST ? this.restDays : this.peakDays;
  }

  private clampDays(value: number, min: number, max: number, fallback: number): number {
    if (Number.isNaN(value)) {
      return fallback;
    }
    return Math.max(min, Math.min(max, value));
  }

  private dayMin(kind: number): number {
    return kind === DAY_REST ? BeanRules.REST_DAYS_MIN : BeanRules.PEAK_DAYS_MIN;
  }

  private dayMax(kind: number): number {
    return kind === DAY_REST ? BeanRules.REST_DAYS_MAX : BeanRules.PEAK_DAYS_MAX;
  }

  private canStepDay(kind: number, delta: number): boolean {
    const next: number = this.dayValue(kind) + delta;
    return next >= this.dayMin(kind) && next <= this.dayMax(kind);
  }

  private stepDay(kind: number, delta: number): void {
    if (!this.canStepDay(kind, delta)) {
      return;
    }
    const next: number = this.dayValue(kind) + delta;
    if (kind === DAY_REST) {
      this.restDays = next;
    } else {
      this.peakDays = next;
    }
  }

  private perGramText(): string {
    return BeanRules.pricePerGramOf(this.gramsValue(), this.priceValue()).toFixed(2);
  }

  private roastLabel(roast: number): Resource {
    if (roast === RoastLevel.ULTRA_LIGHT) {
      return $r('app.string.roastUltraLight');
    }
    if (roast === RoastLevel.LIGHT) {
      return $r('app.string.roastLight');
    }
    if (roast === RoastLevel.MEDIUM_DARK) {
      return $r('app.string.roastMediumDark');
    }
    if (roast === RoastLevel.DARK) {
      return $r('app.string.roastDark');
    }
    return $r('app.string.roastMedium');
  }

  private categoryLabel(category: number): Resource {
    return category === BeanCategory.ESPRESSO
      ? $r('app.string.categoryEspresso')
      : $r('app.string.categoryPourOver');
  }

  private compositionLabel(composition: number): Resource {
    return composition === BeanComposition.BLEND
      ? $r('app.string.compositionBlend')
      : $r('app.string.compositionSoe');
  }

  private processLabel(process: number): Resource {
    if (process === ProcessType.WASHED) {
      return $r('app.string.processWashed');
    }
    if (process === ProcessType.NATURAL) {
      return $r('app.string.processNatural');
    }
    if (process === ProcessType.HONEY) {
      return $r('app.string.processHoney');
    }
    if (process === ProcessType.ANAEROBIC) {
      return $r('app.string.processAnaerobic');
    }
    return $r('app.string.processOther');
  }

  /** 选项类型 → 可选项取值；只在分类 / 组成 / 烘焙 / 处理法上使用。 */
  private optionValues(kind: number): number[] {
    if (kind === OPTION_CATEGORY) {
      return this.categoryOptions;
    }
    if (kind === OPTION_COMPOSITION) {
      return this.compositionOptions;
    }
    if (kind === OPTION_ROAST) {
      return this.roastOptions;
    }
    return this.processOptions;
  }

  private optionLabel(kind: number, value: number): Resource {
    if (kind === OPTION_CATEGORY) {
      return this.categoryLabel(value);
    }
    if (kind === OPTION_COMPOSITION) {
      return this.compositionLabel(value);
    }
    if (kind === OPTION_ROAST) {
      return this.roastLabel(value);
    }
    return this.processLabel(value);
  }

  private storageLabel(kind: number, value: number): Resource {
    if (kind === OPTION_STORAGE_OPENED) {
      return value === STORAGE_ON ? $r('app.string.beanStorageOpened') : $r('app.string.beanStorageUnopened');
    }
    return value === STORAGE_ON ? $r('app.string.beanStorageRefrigerated') : $r('app.string.beanStorageUnrefrigerated');
  }

  private isProcessSelected(process: number): boolean {
    for (let index = 0; index < this.processes.length; index++) {
      if (this.processes[index] === process) {
        return true;
      }
    }
    return false;
  }

  private toggleProcess(process: number): void {
    const next: number[] = [];
    let removed: boolean = false;
    for (let index = 0; index < this.processes.length; index++) {
      if (this.processes[index] === process) {
        removed = true;
      } else {
        next.push(this.processes[index]);
      }
    }
    if (!removed) {
      next.push(process);
    }
    this.processes = next;
  }

  private selectOption(kind: number, value: number): void {
    if (kind === OPTION_CATEGORY) {
      this.category = value;
    } else if (kind === OPTION_COMPOSITION) {
      this.composition = value;
    } else if (kind === OPTION_ROAST) {
      this.roast = value;
    } else if (kind === OPTION_PROCESS) {
      this.toggleProcess(value);
    } else if (kind === OPTION_STORAGE_OPENED) {
      this.storageOpened = value === STORAGE_ON;
    } else {
      this.storageRefrigerated = value === STORAGE_ON;
    }
  }

  /**
   * 选中态必须在 Builder 内部读取：参数化 @Builder 是按值传递，
   * 把 this.state 当作实参传入时状态变化不会触发该子树刷新（点击后看起来“选不中”）。
   */
  private isOptionSelected(kind: number, value: number): boolean {
    if (kind === OPTION_CATEGORY) {
      return this.category === value;
    }
    if (kind === OPTION_COMPOSITION) {
      return this.composition === value;
    }
    if (kind === OPTION_ROAST) {
      return this.roast === value;
    }
    if (kind === OPTION_PROCESS) {
      return this.isProcessSelected(value);
    }
    return this.isStorageSelected(kind, value);
  }

  private isStorageSelected(kind: number, value: number): boolean {
    const current: boolean = kind === OPTION_STORAGE_OPENED ? this.storageOpened : this.storageRefrigerated;
    return current === (value === STORAGE_ON);
  }

  private addFlavor(): void {
    const value: string = this.flavorDraft.trim();
    if (value.length === 0) {
      return;
    }
    for (let index = 0; index < this.flavors.length; index++) {
      if (this.flavors[index] === value) {
        this.flavorDraft = '';
        return;
      }
    }
    const next: string[] = this.copyStrings(this.flavors);
    next.push(value);
    this.flavors = next;
    this.flavorDraft = '';
  }

  private removeFlavor(target: string): void {
    const next: string[] = [];
    for (let index = 0; index < this.flavors.length; index++) {
      if (this.flavors[index] !== target) {
        next.push(this.flavors[index]);
      }
    }
    this.flavors = next;
  }

  private openDatePicker(): void {
    const parsed: Date | null = BeanRules.parseDate(this.roastDate);
    const selected: Date = parsed === null ? new Date() : parsed;
    this.getUIContext().showDatePickerDialog({
      start: new Date(2000, 0, 1),
      end: new Date(),
      selected: selected,
      onDateAccept: (value: Date) => {
        this.roastDate = BeanRules.makeDateKey(value.getFullYear(), value.getMonth() + 1, value.getDate());
      }
    });
  }

  private onFieldChange(field: number, text: string): void {
    if (field === FIELD_NAME) {
      this.name = text;
    } else if (field === FIELD_GRAMS) {
      this.gramsText = text;
    } else if (field === FIELD_PRICE) {
      this.priceText = text;
    } else if (field === FIELD_ORIGIN) {
      this.origin = text;
    } else if (field === FIELD_ESTATE) {
      this.estate = text;
    } else if (field === FIELD_VARIETY) {
      this.variety = text;
    } else if (field === FIELD_ALTITUDE) {
      this.altitude = text;
    } else if (field === FIELD_CONSUMED) {
      this.consumedText = text;
    } else if (field === FIELD_ROASTER) {
      this.roaster = text;
    } else if (field === FIELD_BLEND) {
      this.blendComponents = text;
    } else if (field === FIELD_DOSE) {
      this.doseText = text;
    } else if (field === FIELD_YIELD) {
      this.yieldText = text;
    } else if (field === FIELD_BREW_SECONDS) {
      this.brewSecondsText = text;
    } else if (field === FIELD_WATER_TEMP) {
      this.waterTempText = text;
    } else if (field === FIELD_GRINDER) {
      this.grinderText = text;
    } else if (field === FIELD_FLOW) {
      this.flowText = text;
    }
  }

  private dateParts(): number[] {
    return BeanRules.dateParts(this.roastDate);
  }

  private async pickImage(): Promise<void> {
    if (this.cuttingOut || this.picking || this.submitting || this.disposed) {
      return;
    }
    const beanId: string = this.beanId.length > 0 ? this.beanId : this.draftId;
    this.picking = true;
    this.imageEpoch += 1;
    const epoch: number = this.imageEpoch;
    const token: number = this.imageDraft.begin();
    let original: string | null = null;
    try {
      original = await BeanImageService.pick(beanId);
    } catch (error) {
      original = null;
    }
    this.picking = false;
    if (this.disposed || this.submitting || epoch !== this.imageEpoch) {
      if (original !== null) {
        this.imageDraft.accept(token, original);
      }
      return;
    }
    if (original === null) {
      this.toast($r('app.string.beanImageNotSelected'));
      return;
    }
    // 抠图期间保持上一张显示；原图先只作为抠图输入，待抠图结束后再一并交给草稿，
    // 避免离页/清理时把正在读取的输入文件提前删除。
    this.cuttingOut = true;
    let cutout: string | null = null;
    try {
      cutout = await BeanImageService.cutout(original, beanId);
    } catch (error) {
      cutout = null;
    }
    if (epoch === this.imageEpoch) {
      this.cuttingOut = false;
    }
    if (this.disposed || this.submitting || epoch !== this.imageEpoch) {
      this.imageDraft.accept(token, original);
      if (cutout !== null) {
        this.imageDraft.accept(token, cutout);
      }
      return;
    }
    let nextImage: string = '';
    let cutoutFailed: boolean = false;
    if (cutout !== null) {
      if (this.imageDraft.accept(token, original)) {
        if (this.imageDraft.accept(token, cutout)) {
          nextImage = cutout;
        } else {
          nextImage = original;
        }
      } else {
        this.imageDraft.accept(token, cutout);
      }
    } else if (this.imageDraft.accept(token, original)) {
      nextImage = original;
      cutoutFailed = true;
    }
    if (nextImage.length > 0) {
      this.imageUri = nextImage;
    }
    if (cutoutFailed) {
      this.toast($r('app.string.beanImageCutoutFailed'));
    }
  }

  private removeImage(): void {
    if (this.cuttingOut || this.picking || this.submitting || this.disposed) {
      return;
    }
    this.imageEpoch += 1;
    this.imageDraft.clear();
    this.imageUri = '';
  }

  private async onSave(): Promise<void> {
    if (this.submitting || this.picking || this.disposed) {
      return;
    }
    if (this.cuttingOut) {
      this.toast($r('app.string.beanImageCuttingWait'));
      return;
    }
    const editing: boolean = this.beanId.length > 0;
    const previous: Bean | null = editing ? BeanVM.find(this.beanId) : null;
    if (editing && previous === null) {
      this.toast($r('app.string.globalErrorMessage'));
      return;
    }
    const name: string = this.name.trim();
    if (name.length === 0) {
      this.toast($r('app.string.beanNameRequired'));
      return;
    }
    const grams: number = this.gramsValue();
    if (grams <= 0) {
      this.toast($r('app.string.beanGramsRequired'));
      return;
    }
    const price: number = this.priceValue();
    if (price < 0) {
      this.toast($r('app.string.beanPriceInvalid'));
      return;
    }
    const roastDate: string = this.roastDate.length > 0 ? this.roastDate : BeanRules.todayKey();
    const stateChanged: boolean = previous === null || previous.storageEvents.length === 0 ||
      previous.storageOpened !== this.storageOpened ||
      previous.storageRefrigerated !== this.storageRefrigerated;
    const events: StorageEvent[] = this.copyEvents(this.storageEvents);
    if (stateChanged) {
      events.push(new StorageEvent(BeanRules.nowStamp(), this.storageOpened, this.storageRefrigerated));
    }
    const restDays: number = this.clampDays(this.restDays, BeanRules.REST_DAYS_MIN,
      BeanRules.REST_DAYS_MAX, BeanRules.DEFAULT_REST_DAYS);
    const peakDays: number = this.clampDays(this.peakDays, BeanRules.PEAK_DAYS_MIN,
      BeanRules.PEAK_DAYS_MAX, BeanRules.DEFAULT_PEAK_DAYS);
    const bean: Bean = new Bean(
      this.beanId.length > 0 ? this.beanId : this.draftId,
      name,
      grams,
      this.remainValue(),
      price,
      this.origin.trim(),
      this.roast,
      this.estate.trim(),
      this.copyNumbers(this.processes),
      this.variety.trim(),
      this.altitude.trim(),
      roastDate,
      this.copyStrings(this.flavors),
      this.category,
      this.composition,
      restDays,
      peakDays,
      this.imageUri,
      this.roaster.trim(),
      this.blendComponents.trim(),
      this.storageOpened,
      this.storageRefrigerated,
      events,
      this.optionalNumber(this.doseText),
      this.optionalNumber(this.yieldText),
      this.optionalNumber(this.brewSecondsText),
      this.optionalNumber(this.waterTempText),
      this.optionalNumber(this.grinderText),
      this.optionalNumber(this.flowText)
    );
    this.submitting = true;
    this.imageEpoch += 1;
    this.imageDraft.saving();
    let saved: boolean = false;
    try {
      saved = await BeanVM.upsert(bean, this.beanId.length > 0);
    } catch (error) {
      saved = false;
    }
    this.submitting = false;
    this.imageDraft.settle(saved);
    if (!saved) {
      if (!this.disposed) {
        this.toast($r('app.string.globalErrorMessage'));
      }
      return;
    }
    if (this.disposed) {
      return;
    }
    this.toast($r('app.string.beanSaved'));
    AppNav.back();
  }

  @Builder
  imageCard() {
    Column({ space: AppTheme.SPACE_SM }) {
      if (this.imageUri.length > 0) {
        Stack({ alignContent: Alignment.TopEnd }) {
          Image(this.imageUri)
            .width('100%')
            .height(180)
            .objectFit(BeanImageService.isCutout(this.imageUri) ? ImageFit.Contain : ImageFit.Cover)
            .backgroundColor(BeanImageService.isCutout(this.imageUri) ? AppTheme.ACCENT_SOFT : Color.Transparent)
            .borderRadius(AppTheme.ROW_RADIUS)
            .accessibilityText($r('app.string.beanImageSection'))
          if (BeanImageService.isCutout(this.imageUri)) {
            Text($r('app.string.beanImageCutoutTag'))
              .fontSize(AppTheme.FONT_TINY)
              .fontColor(AppTheme.ACCENT)
              .padding({ left: AppTheme.SPACE_SM, right: AppTheme.SPACE_SM, top: 2, bottom: 2 })
              .backgroundColor(AppTheme.CARD_BG)
              .borderRadius(AppTheme.SPACE_SM)
              .margin(AppTheme.SPACE_SM)
          }
        }
        .width('100%')
        .height(180)

        if (this.cuttingOut) {
          Row({ space: AppTheme.SPACE_SM }) {
            LoadingProgress()
              .width(AppTheme.ICON_MD)
              .height(AppTheme.ICON_MD)
              .color(AppTheme.ACCENT)
            Text($r('app.string.beanImageCutting'))
              .fontSize(AppTheme.FONT_CAPTION)
              .fontColor(AppTheme.TEXT_SECONDARY)
          }
          .width('100%')
        }

        Row({ space: AppTheme.SPACE_LG }) {
          Text($r('app.string.beanImageChange'))
            .fontSize(AppTheme.FONT_BODY)
            .fontColor(this.cuttingOut ? AppTheme.TEXT_TERTIARY : AppTheme.ACCENT)
            .height(AppTheme.MIN_TOUCH)
            .enabled(!this.cuttingOut)
            .onClick(() => {
              this.pickImage();
            })
          Text($r('app.string.beanImageRemove'))
            .fontSize(AppTheme.FONT_BODY)
            .fontColor(this.cuttingOut ? AppTheme.TEXT_TERTIARY : AppTheme.ERROR)
            .height(AppTheme.MIN_TOUCH)
            .enabled(!this.cuttingOut)
            .onClick(() => {
              this.removeImage();
            })
        }
        .width('100%')
        .justifyContent(FlexAlign.End)
      } else {
        Column({ space: AppTheme.SPACE_SM }) {
          SymbolGlyph($r('sys.symbol.camera'))
            .fontSize(AppTheme.ICON_LG)
            .fontColor([AppTheme.ACCENT])
          Text($r('app.string.beanImageUpload'))
            .fontSize(AppTheme.FONT_BODY)
            .fontColor(AppTheme.TEXT_PRIMARY)
          Text($r('app.string.beanImageHint'))
            .fontSize(AppTheme.FONT_TINY)
            .fontColor(AppTheme.TEXT_TERTIARY)
        }
        .width('100%')
        .height(140)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(AppTheme.GAUGE_TRACK)
        .borderRadius(AppTheme.ROW_RADIUS)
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
  sectionTitle(title: Resource) {
    Text(title)
      .fontSize(AppTheme.FONT_CAPTION)
      .fontColor(AppTheme.TEXT_TERTIARY)
      .width('100%')
  }

  @Builder
  fieldLabel(label: Resource) {
    Text(label)
      .fontSize(AppTheme.FONT_CAPTION)
      .fontColor(AppTheme.TEXT_SECONDARY)
  }

  @Builder
  optionChip(kind: number, value: number) {
    Text(this.optionLabel(kind, value))
      .fontSize(AppTheme.FONT_BODY)
      .fontWeight(this.isOptionSelected(kind, value) ? AppTheme.WEIGHT_MEDIUM : AppTheme.WEIGHT_REGULAR)
      .fontColor(this.isOptionSelected(kind, value) ? AppTheme.ACCENT : AppTheme.TEXT_SECONDARY)
      .height(AppTheme.CHIP_HEIGHT)
      .padding({ left: AppTheme.SPACE_LG, right: AppTheme.SPACE_LG })
      .backgroundColor(this.isOptionSelected(kind, value) ? AppTheme.ACCENT_SOFT : AppTheme.GAUGE_TRACK)
      .borderRadius(AppTheme.CHIP_RADIUS)
      .border({
        width: this.isOptionSelected(kind, value) ? 1 : 0,
        color: AppTheme.ACCENT
      })
      .textAlign(TextAlign.Center)
      .margin({ right: AppTheme.SPACE_SM, bottom: AppTheme.SPACE_SM })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: AppTheme.PRESS_SCALE })
      .accessibilityText(this.optionLabel(kind, value))
      .onClick(() => {
        this.selectOption(kind, value);
      })
  }

  @Builder
  optionRow(label: Resource, kind: number) {
    Column({ space: AppTheme.SPACE_XS }) {
      this.fieldLabel(label)
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.optionValues(kind), (value: number) => {
          this.optionChip(kind, value)
        }, (value: number) => `option-${kind}-${value}`)
      }
      .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  textInputField(label: Resource, value: string, placeholder: ResourceStr, field: number, inputType: InputType) {
    Column({ space: AppTheme.SPACE_XS }) {
      this.fieldLabel(label)
      TextInput({ text: value, placeholder: placeholder })
        .type(inputType)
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
          this.onFieldChange(field, text);
        })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  basicsCard() {
    Column({ space: AppTheme.SPACE_MD }) {
      this.textInputField($r('app.string.beanNameLabel'), this.name,
        $r('app.string.beanNameHint'), FIELD_NAME, InputType.Normal)
      Row({ space: AppTheme.SPACE_MD }) {
        Column() {
          this.optionRow($r('app.string.beanCategoryLabel'), OPTION_CATEGORY)
        }
        .layoutWeight(1)
        Column() {
          this.optionRow($r('app.string.beanCompositionLabel'), OPTION_COMPOSITION)
        }
        .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
    }
    .width('100%')
    .padding(AppTheme.CARD_PADDING)
    .backgroundColor(AppTheme.CARD_BG)
    .borderRadius(AppTheme.CARD_RADIUS)
  }

  @Builder
  specCard() {
    Column({ space: AppTheme.SPACE_MD }) {
      Row({ space: AppTheme.SPACE_MD }) {
        Column() {
          this.textInputField($r('app.string.beanGramsLabel'), this.gramsText, $r('app.string.beanGramsHint'),
            FIELD_GRAMS, InputType.Number)
        }
        .layoutWeight(1)

        Column() {
          this.textInputField($r('app.string.beanConsumedLabel'), this.consumedText,
            $r('app.string.beanConsumedHint'), FIELD_CONSUMED, InputType.NUMBER_DECIMAL)
        }
        .layoutWeight(1)

        Column() {
          this.textInputField($r('app.string.beanPriceLabel'), this.priceText, $r('app.string.beanPriceHint'),
            FIELD_PRICE, InputType.NUMBER_DECIMAL)
        }
        .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)

      Divider().color(AppTheme.DIVIDER)

      Row({ space: AppTheme.SPACE_SM }) {
        Text($r('app.string.beanRemainComputed'))
          .fontSize(AppTheme.FONT_BODY)
          .fontColor(AppTheme.TEXT_SECONDARY)
          .layoutWeight(1)
        Text($r('app.string.beanGramsValue', this.formatGrams(this.remainValue())))
          .fontSize(AppTheme.FONT_HEADING)
          .fontWeight(AppTheme.WEIGHT_BOLD)
          .fontColor(AppTheme.TEXT_PRIMARY)
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)

      Row({ space: AppTheme.SPACE_SM }) {
        Text($r('app.string.beanPricePerGramLabel'))
          .fontSize(AppTheme.FONT_BODY)
          .fontColor(AppTheme.TEXT_SECONDARY)
          .layoutWeight(1)
        Text(this.perGramText())
          .fontSize(AppTheme.FONT_HEADING)
          .fontWeight(AppTheme.WEIGHT_BOLD)
          .fontColor(AppTheme.ACCENT)
        Text($r('app.string.beanPerGramUnit'))
          .fontSize(AppTheme.FONT_CAPTION)
          .fontColor(AppTheme.TEXT_TERTIARY)
          .padding({ bottom: 2 })
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)
    }
    .width('100%')
    .padding(AppTheme.CARD_PADDING)
    .backgroundColor(AppTheme.CARD_BG)
    .borderRadius(AppTheme.CARD_RADIUS)
  }

  @Builder
  extractionCard() {
    Column({ space: AppTheme.SPACE_MD }) {
      Text($r('app.string.beanExtractionHint'))
        .fontSize(AppTheme.FONT_TINY)
        .fontColor(AppTheme.TEXT_TERTIARY)
        .width('100%')

      Row({ space: AppTheme.SPACE_MD }) {
        Column() {
          this.textInputField($r('app.string.beanDoseLabel'), this.doseText,
            $r('app.string.beanDoseHint'), FIELD_DOSE, InputType.NUMBER_DECIMAL)
        }
        .layoutWeight(1)

        Column() {
          this.textInputField($r('app.string.beanYieldLabel'), this.yieldText,
            $r('app.string.beanYieldHint'), FIELD_YIELD, InputType.NUMBER_DECIMAL)
        }
        .layoutWeight(1)
      }
      .width('100%')

      Row({ space: AppTheme.SPACE_MD }) {
        Column() {
          this.textInputField($r('app.string.beanExtractionTimeLabel'), this.brewSecondsText,
            $r('app.string.beanExtractionTimeHint'), FIELD_BREW_SECONDS, InputType.NUMBER_DECIMAL)
        }
        .layoutWeight(1)

        Column() {
          this.textInputField($r('app.string.beanWaterTempLabel'), this.waterTempText,
            $r('app.string.beanWaterTempHint'), FIELD_WATER_TEMP, InputType.NUMBER_DECIMAL)
        }
        .layoutWeight(1)
      }
      .width('100%')

      Row({ space: AppTheme.SPACE_MD }) {
        Column() {
          this.textInputField($r('app.string.beanGrindLabel'), this.grinderText,
            $r('app.string.beanGrindHint'), FIELD_GRINDER, InputType.NUMBER_DECIMAL)
        }
        .layoutWeight(1)

        Column() {
          this.textInputField($r('app.string.beanFlowLabel'), this.flowText,
            $r('app.string.beanFlowHint'), FIELD_FLOW, InputType.NUMBER_DECIMAL)
        }
        .layoutWeight(1)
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
  originCard() {
    Column({ space: AppTheme.SPACE_MD }) {
      Row({ space: AppTheme.SPACE_MD }) {
        Column() {
          this.textInputField($r('app.string.beanOriginLabel'), this.origin,
            $r('app.string.beanOriginHint'), FIELD_ORIGIN, InputType.Normal)
        }
        .layoutWeight(1)

        Column() {
          this.textInputField($r('app.string.beanEstateLabel'), this.estate,
            $r('app.string.beanEstateHint'), FIELD_ESTATE, InputType.Normal)
        }
        .layoutWeight(1)
      }
      .width('100%')

      Row({ space: AppTheme.SPACE_MD }) {
        Column() {
          this.textInputField($r('app.string.beanVarietyLabel'), this.variety,
            $r('app.string.beanVarietyHint'), FIELD_VARIETY, InputType.Normal)
        }
        .layoutWeight(1)

        Column() {
          this.textInputField($r('app.string.beanAltitudeLabel'), this.altitude,
            $r('app.string.beanAltitudeHint'), FIELD_ALTITUDE, InputType.Normal)
        }
        .layoutWeight(1)
      }
      .width('100%')

      this.textInputField($r('app.string.roasterLabel'), this.roaster,
        $r('app.string.roasterHint'), FIELD_ROASTER, InputType.Normal)

      this.textInputField($r('app.string.blendComponentsLabel'), this.blendComponents,
        $r('app.string.blendComponentsHint'), FIELD_BLEND, InputType.Normal)
    }
    .width('100%')
    .padding(AppTheme.CARD_PADDING)
    .backgroundColor(AppTheme.CARD_BG)
    .borderRadius(AppTheme.CARD_RADIUS)
  }

  @Builder
  storageChip(kind: number, value: number) {
    Text(this.storageLabel(kind, value))
      .fontSize(AppTheme.FONT_BODY)
      .fontWeight(this.isOptionSelected(kind, value) ? AppTheme.WEIGHT_MEDIUM : AppTheme.WEIGHT_REGULAR)
      .fontColor(this.isOptionSelected(kind, value) ? AppTheme.ACCENT : AppTheme.TEXT_SECONDARY)
      .height(AppTheme.CHIP_HEIGHT)
      .padding({ left: AppTheme.SPACE_LG, right: AppTheme.SPACE_LG })
      .backgroundColor(this.isOptionSelected(kind, value) ? AppTheme.ACCENT_SOFT : AppTheme.GAUGE_TRACK)
      .borderRadius(AppTheme.CHIP_RADIUS)
      .border({
        width: this.isOptionSelected(kind, value) ? 1 : 0,
        color: AppTheme.ACCENT
      })
      .textAlign(TextAlign.Center)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: AppTheme.PRESS_SCALE })
      .accessibilityText(this.storageLabel(kind, value))
      .onClick(() => {
        this.selectOption(kind, value);
      })
  }

  @Builder
  storageCard() {
    Column({ space: AppTheme.SPACE_MD }) {
      Row({ space: AppTheme.SPACE_SM }) {
        Text($r('app.string.beanStorageOpenedLabel'))
          .fontSize(AppTheme.FONT_CAPTION)
          .fontColor(AppTheme.TEXT_SECONDARY)
          .layoutWeight(1)
        this.storageChip(OPTION_STORAGE_OPENED, STORAGE_OFF)
        this.storageChip(OPTION_STORAGE_OPENED, STORAGE_ON)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: AppTheme.SPACE_SM }) {
        Text($r('app.string.beanStorageRefrigeratedLabel'))
          .fontSize(AppTheme.FONT_CAPTION)
          .fontColor(AppTheme.TEXT_SECONDARY)
          .layoutWeight(1)
        this.storageChip(OPTION_STORAGE_REFRIGERATED, STORAGE_OFF)
        this.storageChip(OPTION_STORAGE_REFRIGERATED, STORAGE_ON)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // 当前存放状态对应的熟成倍率（与时间条预览同一套折算）。
      Row({ space: AppTheme.SPACE_SM }) {
        Text($r('app.string.beanMaturationFactorLabel'))
          .fontSize(AppTheme.FONT_CAPTION)
          .fontColor(AppTheme.TEXT_SECONDARY)
          .layoutWeight(1)
        Text($r('app.string.beanMaturationFactor',
          BeanRules.maturationFactorText(this.storageOpened, this.storageRefrigerated)))
          .fontSize(AppTheme.FONT_CAPTION)
          .fontWeight(AppTheme.WEIGHT_MEDIUM)
          .fontColor(this.storageRefrigerated || this.storageOpened ? AppTheme.ACCENT : AppTheme.TEXT_SECONDARY)
          .padding({ left: AppTheme.SPACE_SM, right: AppTheme.SPACE_SM, top: 2, bottom: 2 })
          .backgroundColor(this.storageRefrigerated || this.storageOpened ? AppTheme.ACCENT_SOFT : AppTheme.GAUGE_TRACK)
          .borderRadius(AppTheme.SPACE_SM)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text($r('app.string.beanStorageHint'))
        .fontSize(AppTheme.FONT_TINY)
        .fontColor(AppTheme.TEXT_TERTIARY)
        .width('100%')

      Text($r('app.string.beanMaturationFactorHint'))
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
  processCard() {
    Column({ space: AppTheme.SPACE_MD }) {
      this.optionRow($r('app.string.beanProcessLabel'), OPTION_PROCESS)
      this.optionRow($r('app.string.beanRoastLabel'), OPTION_ROAST)
    }
    .width('100%')
    .padding(AppTheme.CARD_PADDING)
    .backgroundColor(AppTheme.CARD_BG)
    .borderRadius(AppTheme.CARD_RADIUS)
  }

  @Builder
  dayStepButton(kind: number, delta: number) {
    Stack() {
      SymbolGlyph(delta < 0 ? $r('sys.symbol.minus') : $r('sys.symbol.plus'))
        .fontSize(AppTheme.ICON_SM)
        .fontColor([this.canStepDay(kind, delta) ? AppTheme.TEXT_PRIMARY : AppTheme.TEXT_TERTIARY])
    }
    .width(AppTheme.MIN_TOUCH)
    .height(AppTheme.MIN_TOUCH)
    .borderRadius(AppTheme.MIN_TOUCH / 2)
    .backgroundColor(AppTheme.GAUGE_TRACK)
    .opacity(this.canStepDay(kind, delta) ? 1 : 0.4)
    .enabled(this.canStepDay(kind, delta))
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: AppTheme.PRESS_SCALE })
    .accessibilityText(delta < 0 ? $r('app.string.beanDaysDecrease') : $r('app.string.beanDaysIncrease'))
    .onClick(() => {
      this.stepDay(kind, delta);
    })
  }

  /** 每支豆子单独的养豆 / 赏味天数；数值在 Builder 内部读取，避免按值传参不刷新。 */
  @Builder
  dayStepper(kind: number, label: Resource) {
    Row({ space: AppTheme.SPACE_SM }) {
      Text(label)
        .fontSize(AppTheme.FONT_BODY)
        .fontColor(AppTheme.TEXT_PRIMARY)
        .layoutWeight(1)
      this.dayStepButton(kind, -1)
      Text($r('app.string.beanDaysValue', this.dayValue(kind)))
        .fontSize(AppTheme.FONT_BODY)
        .fontWeight(AppTheme.WEIGHT_MEDIUM)
        .fontColor(AppTheme.TEXT_PRIMARY)
        .width(64)
        .textAlign(TextAlign.Center)
      this.dayStepButton(kind, 1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  timelineCard() {
    Column({ space: AppTheme.SPACE_MD }) {
      Row({ space: AppTheme.SPACE_SM }) {
        Text($r('app.string.beanRoastDateLabel'))
          .fontSize(AppTheme.FONT_BODY)
          .fontColor(AppTheme.TEXT_PRIMARY)
          .layoutWeight(1)
        Text($r('app.string.beanDateDisplay', this.dateParts()[0], this.dateParts()[1],
          this.dateParts()[2]))
          .fontSize(AppTheme.FONT_BODY)
          .fontColor(AppTheme.TEXT_SECONDARY)
        SymbolGlyph($r('sys.symbol.calendar'))
          .fontSize(AppTheme.ICON_SM)
          .fontColor([AppTheme.TEXT_SECONDARY])
      }
      .width('100%')
      .height(AppTheme.SETTING_ROW_HEIGHT)
      .accessibilityText($r('app.string.beanRoastDateLabel'))
      .onClick(() => {
        this.openDatePicker();
      })

      Divider().color(AppTheme.DIVIDER)

      this.dayStepper(DAY_REST, $r('app.string.beanRestDaysLabel'))
      this.dayStepper(DAY_PEAK, $r('app.string.beanPeakDaysLabel'))

      Text($r('app.string.beanStageAutoHint'))
        .fontSize(AppTheme.FONT_TINY)
        .fontColor(AppTheme.TEXT_TERTIARY)
        .width('100%')

      Column({ space: AppTheme.SPACE_SM }) {
        Text($r('app.string.beanStageBarTitle'))
          .fontSize(AppTheme.FONT_CAPTION)
          .fontColor(AppTheme.TEXT_SECONDARY)
          .width('100%')
        BeanStageBar({
          roastDate: this.roastDate,
          restDays: this.restDays,
          peakDays: this.peakDays,
          opened: this.storageOpened,
          refrigerated: this.storageRefrigerated,
          showSegmentLabels: true,
          showStageName: true
        })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding(AppTheme.CARD_PADDING)
    .backgroundColor(AppTheme.CARD_BG)
    .borderRadius(AppTheme.CARD_RADIUS)
  }

  @Builder
  flavorCard() {
    // 标签输入域：胶囊与输入框同处一个凹槽内，比“胶囊 + 输入框 + 实心加号”更像原生标签输入。
    Column({ space: AppTheme.SPACE_SM }) {
      if (this.flavors.length > 0) {
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(this.flavors, (flavor: string, index: number) => {
            Row({ space: AppTheme.SPACE_XS }) {
              Text(flavor)
                .fontSize(AppTheme.FONT_CAPTION)
                .fontColor(AppTheme.TEXT_PRIMARY)
              SymbolGlyph($r('sys.symbol.xmark'))
                .fontSize(AppTheme.FONT_TINY)
                .fontColor([AppTheme.TEXT_TERTIARY])
            }
            .height(AppTheme.SPACE_XL + AppTheme.SPACE_XS)
            .padding({ left: AppTheme.SPACE_MD, right: AppTheme.SPACE_SM })
            .backgroundColor(AppTheme.CARD_BG)
            .borderRadius(AppTheme.CHIP_RADIUS)
            .border({ width: AppTheme.FALLBACK_BORDER_WIDTH, color: AppTheme.DIVIDER })
            .margin({ right: AppTheme.SPACE_SM, bottom: AppTheme.SPACE_SM })
            .accessibilityText($r('app.string.beanFlavorRemove', flavor))
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: AppTheme.PRESS_SCALE })
            .onClick(() => {
              this.removeFlavor(flavor);
            })
          }, (flavor: string, index: number) => `${flavor}-${index}`)
        }
        .width('100%')
      }

      Row({ space: AppTheme.SPACE_SM }) {
        TextInput({ text: this.flavorDraft, placeholder: $r('app.string.beanFlavorHint') })
          .height(AppTheme.MIN_TOUCH)
          .layoutWeight(1)
          .fontSize(AppTheme.FONT_BODY)
          .fontColor(AppTheme.TEXT_PRIMARY)
          .placeholderColor(AppTheme.TEXT_TERTIARY)
          .caretColor(AppTheme.ACCENT)
          .backgroundColor(Color.Transparent)
          .padding({ left: 0, right: 0 })
          .onChange((text: string) => {
            this.flavorDraft = text;
          })
          .onSubmit(() => {
            this.addFlavor();
          })

        Stack() {
          SymbolGlyph($r('sys.symbol.plus'))
            .fontSize(AppTheme.ICON_SM)
            .fontColor([AppTheme.ACCENT])
        }
        .width(AppTheme.RECOMMENDED_TOUCH - AppTheme.SPACE_SM)
        .height(AppTheme.RECOMMENDED_TOUCH - AppTheme.SPACE_SM)
        .borderRadius((AppTheme.RECOMMENDED_TOUCH - AppTheme.SPACE_SM) / 2)
        .backgroundColor(AppTheme.ACCENT_SOFT)
        .opacity(this.flavorDraft.trim().length > 0 ? 1 : 0.5)
        .enabled(this.flavorDraft.trim().length > 0)
        .accessibilityText($r('app.string.beanFlavorHint'))
        .onClick(() => {
          this.addFlavor();
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding(AppTheme.SPACE_MD)
    .backgroundColor(AppTheme.GAUGE_TRACK)
    .borderRadius(AppTheme.ROW_RADIUS)
  }

  private titleBarOptions(): Record<string, Object> {
    return immersiveTitleBar(this.pageTitle(), [
      titleBarAction($r('app.string.saveTitle'), $r('sys.symbol.checkmark'), () => {
        this.onSave();
      })
    ]);
  }

  build() {
    HdsNavDestination() {
      Scroll() {
        Column({ space: AppTheme.SPACE_MD }) {
          this.sectionTitle($r('app.string.beanImageSection'))
          this.imageCard()
          this.sectionTitle($r('app.string.beanSectionBasic'))
          this.basicsCard()
          this.sectionTitle($r('app.string.beanStorageSection'))
          this.storageCard()
          this.sectionTitle($r('app.string.beanSectionSpec'))
          this.specCard()
          this.sectionTitle($r('app.string.beanSectionExtraction'))
          this.extractionCard()
          this.sectionTitle($r('app.string.beanSectionOrigin'))
          this.originCard()
          this.sectionTitle($r('app.string.beanSectionProcess'))
          this.processCard()
          this.sectionTitle($r('app.string.beanSectionTimeline'))
          this.timelineCard()
          this.sectionTitle($r('app.string.beanFlavorLabel'))
          this.flavorCard()
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({
          left: AppTheme.PAGE_PADDING,
          right: AppTheme.PAGE_PADDING,
          top: AppTheme.TITLE_BAR_CONTENT_INSET,
          bottom: AppTheme.SPACE_XL
        })
      }
      .width('100%')
      .height('100%')
      .scrollBar(BarState.Off)
      .align(Alignment.TopStart)
      .backgroundColor(AppTheme.BG)
    }
    .titleBar(this.titleBarOptions())
    .titleMode(HdsNavDestinationTitleMode.MINI)
    .systemTransition(NavigationSystemTransitionType.SLIDE_RIGHT)
    .backgroundColor(AppTheme.BG)
  }
}
