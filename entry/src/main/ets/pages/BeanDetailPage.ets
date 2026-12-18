import { HdsNavDestination } from '@kit.UIDesignKit';
import { AppNav, AppRoutes } from '../common/AppRoutes';
import { AppTheme, alphaColor } from '../common/AppTheme';
import { Bean, BeanRules, RoastLevel, StorageEvent } from '../domain/bean';
import { BeanVM } from '../viewmodels/BeanVM';
import { BeanImageService } from '../services/bean-image';
import { BeanStageBar } from '../components/BeanStageBar';
import { CapsuleFill, GlassCapsule } from '../components/GlassCapsule';

/**
 * 豆子详情（原样式）。
 *
 * 顶部保留全宽图片区：原图 Cover、抠图 Contain、无图用自制豆袋卡；返回/更多在图片上。
 * 下方信息卡：名称/价格、风味、存放状态时间轴、豆子详情、烘焙信息与赏味时间条；
 * 底部固定「剩余 + 记一杯」。
 */
@Component
export struct BeanDetailPage {
  @Prop beanId: string = '';
  @StorageProp('beanRevision') @Watch('refresh') beanRevision: number = 0;
  @StorageProp('safeAreaTopPx') safeAreaTopPx: number = 0;
  @StorageProp('safeAreaBottomPx') safeAreaBottomPx: number = 0;
  @State private bean: Bean | null = null;
  @State private pageEpoch: boolean = false;
  @State private deductVisible: boolean = false;
  @State private deductBeanId: string = '';
  @State private deductText: string = '18';
  private deducting: boolean = false;
  private deleting: boolean = false;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.refresh();
  }

  aboutToDisappear(): void {
    this.disposed = true;
  }

  refresh(): void {
    if (this.disposed) {
      return;
    }
    this.bean = BeanVM.find(this.beanId);
    this.pageEpoch = !this.pageEpoch;
  }

  private topInset(): number {
    if (this.safeAreaTopPx <= 0) {
      return AppTheme.SPACE_LG;
    }
    return this.getUIContext().px2vp(this.safeAreaTopPx) + AppTheme.SPACE_SM;
  }

  private bottomInset(): number {
    return this.safeAreaBottomPx > 0
      ? this.getUIContext().px2vp(this.safeAreaBottomPx)
      : 0;
  }

  private toast(message: Resource): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message });
    } catch (error) {
      // Toast 属于可选反馈。
    }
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
    return category === 0 ? $r('app.string.categoryPourOver') : $r('app.string.categoryEspresso');
  }

  private compositionLabel(composition: number): Resource {
    return composition === 0 ? $r('app.string.compositionSoe') : $r('app.string.compositionBlend');
  }

  private processLabel(process: number): Resource {
    if (process === 0) {
      return $r('app.string.processWashed');
    }
    if (process === 1) {
      return $r('app.string.processNatural');
    }
    if (process === 2) {
      return $r('app.string.processHoney');
    }
    if (process === 3) {
      return $r('app.string.processAnaerobic');
    }
    return $r('app.string.processOther');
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

  private gramsText(value: number): string {
    return this.numberText(value);
  }

  private altitudeText(value: string): string {
    const text: string = value.trim();
    if (text.length === 0) {
      return '—';
    }
    if (text.toLowerCase().endsWith('m')) {
      return text;
    }
    return `${text} m`;
  }

  private plainOrDash(value: string): string {
    return value.trim().length === 0 ? '—' : value;
  }

  /** 萃取参数为 0/未记录时显示占位符；单位由字段标签携带。 */
  private extractionNumber(value: number): string {
    if (value <= 0) {
      return '—';
    }
    return this.numberText(value);
  }

  private perGram(): string {
    const bean: Bean | null = this.bean;
    return bean === null ? '0.00' : BeanRules.pricePerGram(bean).toFixed(2);
  }

  private shownBean(): Bean {
    if (this.bean !== null) {
      return this.bean;
    }
    return new Bean('', '', 0, 0, 0, '', RoastLevel.MEDIUM, '', [], '', '', BeanRules.todayKey(),
      [], 0, 0, BeanRules.DEFAULT_REST_DAYS, BeanRules.DEFAULT_PEAK_DAYS, '');
  }

  private reversedEvents(events: StorageEvent[]): StorageEvent[] {
    const result: StorageEvent[] = [];
    for (let index = events.length - 1; index >= 0; index--) {
      result.push(events[index]);
    }
    return result;
  }

  private menuItems(bean: Bean): MenuElement[] {
    return [
      {
        value: $r('app.string.beanDetailEdit'),
        action: () => {
          AppNav.push(AppRoutes.BEAN_EDIT, bean.id);
        }
      },
      {
        value: $r('app.string.beanDeductMenu'),
        action: () => {
          this.openDeduct(bean);
        }
      },
      {
        value: $r('app.string.beanDetailDelete'),
        action: () => {
          this.confirmDelete(bean);
        }
      }
    ];
  }

  private openDeduct(bean: Bean): void {
    if (this.deducting || this.deleting || this.disposed) {
      return;
    }
    const remain: number = BeanRules.remainOf(bean);
    this.deductBeanId = bean.id;
    this.deductText = remain > 0 ? this.gramsText(Math.min(18, remain)) : '';
    this.deductVisible = true;
  }

  private deductValue(): number {
    const value: number = Number(this.deductText);
    return Number.isNaN(value) ? 0 : value;
  }

  /** 克数输入：只保留数字与一个小数点，支持小数库存。 */
  private gramsInput(text: string): string {
    const normalized: string = text.replace(',', '.');
    let result: string = '';
    let hasDot: boolean = false;
    for (let index = 0; index < normalized.length; index++) {
      const ch: string = normalized.charAt(index);
      if (ch >= '0' && ch <= '9') {
        result += ch;
      } else if ((ch === '.' || ch === '。') && !hasDot) {
        hasDot = true;
        result += '.';
      }
    }
    if (result.startsWith('.')) {
      result = `0${result}`;
    }
    return result;
  }

  private deductRemain(): number {
    const bean: Bean | null = BeanVM.find(this.deductBeanId);
    return bean === null ? 0 : this.normalizeNumber(BeanRules.remainOf(bean));
  }

  private async confirmDeduct(): Promise<void> {
    if (this.deducting || this.deleting || this.disposed) {
      return;
    }
    const bean: Bean | null = BeanVM.find(this.deductBeanId);
    if (bean === null) {
      this.deductVisible = false;
      return;
    }
    const grams: number = this.deductValue();
    if (grams <= 0 || grams > this.deductRemain()) {
      this.toast($r('app.string.beanDeductInvalid'));
      return;
    }
    this.deducting = true;
    let ok: boolean = false;
    try {
      ok = await BeanVM.deduct(bean.id, grams);
    } catch (error) {
      ok = false;
    }
    this.deducting = false;
    if (!ok) {
      if (!this.disposed) {
        this.toast($r('app.string.globalErrorMessage'));
      }
      return;
    }
    if (this.disposed) {
      return;
    }
    this.deductVisible = false;
    this.toast($r('app.string.beanDeductDone', this.gramsText(grams)));
    this.refresh();
  }

  private async removeBean(bean: Bean): Promise<void> {
    if (this.deleting || this.disposed) {
      return;
    }
    this.deleting = true;
    let ok: boolean = false;
    try {
      ok = await BeanVM.remove(bean.id);
    } catch (error) {
      ok = false;
    }
    this.deleting = false;
    if (!ok) {
      if (!this.disposed) {
        this.toast($r('app.string.globalErrorMessage'));
      }
      return;
    }
    if (this.disposed) {
      return;
    }
    this.toast($r('app.string.beanDeleted'));
    AppNav.back();
  }

  private confirmDelete(bean: Bean): void {
    if (this.deleting || this.disposed) {
      return;
    }
    this.getUIContext().showAlertDialog({
      title: $r('app.string.beanDeleteTip'),
      message: bean.name,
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
          this.removeBean(bean);
        }
      }
    });
  }

  @Builder
  backButton() {
    // 图片上的圆形按钮：沉浸光感材质承载（docs/design.md 3.4），不可用时半透明白 + 发丝亮边。
    GlassCapsule({
      fixedWidth: AppTheme.MIN_TOUCH,
      capsuleHeight: AppTheme.MIN_TOUCH,
      capsuleRadius: AppTheme.MIN_TOUCH / 2,
      capsuleFill: CapsuleFill.OnImage,
      floating: true
    }) {
      Stack() {
        SymbolGlyph($r('sys.symbol.chevron_left'))
          .fontSize(AppTheme.ICON_MD)
          .fontColor([AppTheme.TEXT_PRIMARY])
      }
      .width('100%')
      .height('100%')
      .accessibilityText($r('app.string.backTitle'))
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: AppTheme.PRESS_SCALE })
      .onClick(() => {
        AppNav.back();
      })
    }
  }

  @Builder
  menuButton(bean: Bean) {
    GlassCapsule({
      fixedWidth: AppTheme.MIN_TOUCH,
      capsuleHeight: AppTheme.MIN_TOUCH,
      capsuleRadius: AppTheme.MIN_TOUCH / 2,
      capsuleFill: CapsuleFill.OnImage,
      floating: true
    }) {
      Stack() {
        SymbolGlyph($r('sys.symbol.more'))
          .fontSize(AppTheme.ICON_MD)
          .fontColor([AppTheme.TEXT_PRIMARY])
      }
      .width('100%')
      .height('100%')
      .accessibilityText($r('app.string.beanDetailInfo'))
      .bindMenu(this.menuItems(bean))
    }
  }

  @Builder
  hero(bean: Bean) {
    Stack() {
      Column()
        .width('100%')
        .height('100%')
        .linearGradient({
          angle: 160,
          colors: [[alphaColor(AppTheme.ACCENT, 0.34), 0], [alphaColor(AppTheme.PEAK, 0.22), 1]]
        })

      if (bean.imageUri.length > 0) {
        if (BeanImageService.isCutout(bean.imageUri)) {
          // 抠图后的豆袋/豆罐放在图片区右侧，避免透明 PNG 被拉伸成背景。
          Row() {
            Blank()
            Image(bean.imageUri)
              .width('54%')
              .height('86%')
              .objectFit(ImageFit.Contain)
          }
          .width('100%')
          .height('100%')
          .padding({ right: AppTheme.PAGE_PADDING, top: AppTheme.SPACE_MD })
          .alignItems(VerticalAlign.Center)
        } else {
          Image(bean.imageUri)
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Cover)
        }
      }

      Column() {
        Row() {
          this.backButton()
          Blank()
          this.menuButton(bean)
        }
        .width('100%')
        .padding({
          left: AppTheme.PAGE_PADDING,
          right: AppTheme.PAGE_PADDING,
          top: this.topInset()
        })

        Blank()

        if (bean.imageUri.length === 0) {
          // 无图片时用自制豆袋标签占位（不使用任何原图素材）。
          Column({ space: AppTheme.SPACE_XS }) {
            SymbolGlyph($r('sys.symbol.cup_fill'))
              .fontSize(AppTheme.ICON_LG)
              .fontColor([AppTheme.ACCENT])
            Text(bean.name)
              .fontSize(AppTheme.FONT_TITLE)
              .fontWeight(AppTheme.WEIGHT_MEDIUM)
              .fontColor(AppTheme.TEXT_PRIMARY)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Row({ space: AppTheme.SPACE_XS }) {
              Text(this.plainOrDash(bean.origin))
                .fontSize(AppTheme.FONT_TINY)
                .fontColor(AppTheme.TEXT_SECONDARY)
              Text('·')
                .fontSize(AppTheme.FONT_TINY)
                .fontColor(AppTheme.TEXT_TERTIARY)
              Text(this.roastLabel(bean.roast))
                .fontSize(AppTheme.FONT_TINY)
                .fontColor(AppTheme.TEXT_SECONDARY)
            }
          }
          .padding({ left: AppTheme.SPACE_LG, right: AppTheme.SPACE_LG, top: AppTheme.SPACE_MD, bottom: AppTheme.SPACE_MD })
          .width(220)
          .backgroundColor(AppTheme.CARD_BG)
          .borderRadius(AppTheme.ROW_RADIUS)
          .shadow({ radius: 16, color: alphaColor('#000000', 0.12), offsetY: 6 })
        }

        Blank()
      }
      .width('100%')
      .height('100%')
      .padding({ bottom: AppTheme.SPACE_LG })
      .alignItems(HorizontalAlign.Center)
    }
    .width('100%')
    .height(300)
  }

  @Builder
  flavorChips(bean: Bean) {
    if (bean.flavors.length === 0) {
      Text('—')
        .fontSize(AppTheme.FONT_BODY)
        .fontColor(AppTheme.TEXT_TERTIARY)
    } else {
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(bean.flavors, (flavor: string, index: number) => {
          Text(flavor)
            .fontSize(AppTheme.FONT_CAPTION)
            .fontColor(AppTheme.TEXT_PRIMARY)
            .height(32)
            .padding({ left: AppTheme.SPACE_MD, right: AppTheme.SPACE_MD })
            .backgroundColor(AppTheme.GAUGE_TRACK)
            .borderRadius(16)
            .margin({ right: AppTheme.SPACE_SM, bottom: AppTheme.SPACE_SM })
        }, (flavor: string, index: number) => `${flavor}-${index}`)
      }
      .width('100%')
      .margin({ bottom: -AppTheme.SPACE_SM })
    }
  }

  @Builder
  detailCell(icon: Resource, label: Resource, value: ResourceStr) {
    Row({ space: AppTheme.SPACE_SM }) {
      SymbolGlyph(icon)
        .fontSize(AppTheme.ICON_MD)
        .fontColor([AppTheme.TEXT_PRIMARY])
        .margin({ top: 2 })
      Column({ space: 2 }) {
        Text(label)
          .fontSize(AppTheme.FONT_TINY)
          .fontColor(AppTheme.TEXT_TERTIARY)
        Text(value)
          .fontSize(AppTheme.FONT_BODY)
          .fontColor(AppTheme.TEXT_PRIMARY)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .layoutWeight(1)
    .padding({ top: AppTheme.SPACE_SM, bottom: AppTheme.SPACE_SM })
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  processCell(bean: Bean) {
    Row({ space: AppTheme.SPACE_SM }) {
      SymbolGlyph($r('sys.symbol.drop'))
        .fontSize(AppTheme.ICON_MD)
        .fontColor([AppTheme.TEXT_PRIMARY])
        .margin({ top: 2 })
      Column({ space: 2 }) {
        Text($r('app.string.beanProcessLabel'))
          .fontSize(AppTheme.FONT_TINY)
          .fontColor(AppTheme.TEXT_TERTIARY)
        Row({ space: AppTheme.SPACE_XS }) {
          if (bean.processes.length === 0) {
            Text('—')
              .fontSize(AppTheme.FONT_BODY)
              .fontColor(AppTheme.TEXT_PRIMARY)
          } else {
            ForEach(bean.processes, (process: number, index: number) => {
              Row({ space: AppTheme.SPACE_XS }) {
                if (index > 0) {
                  Text('/')
                    .fontSize(AppTheme.FONT_BODY)
                    .fontColor(AppTheme.TEXT_TERTIARY)
                }
                Text(this.processLabel(process))
                  .fontSize(AppTheme.FONT_BODY)
                  .fontColor(AppTheme.TEXT_PRIMARY)
              }
            }, (process: number, index: number) => `${bean.id}-proc-${index}`)
          }
        }
        .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .layoutWeight(1)
    .padding({ top: AppTheme.SPACE_SM, bottom: AppTheme.SPACE_SM })
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  content(bean: Bean) {
    Column({ space: AppTheme.SPACE_MD }) {
      Column({ space: AppTheme.SPACE_XS }) {
        Text(bean.name)
          .fontSize(AppTheme.FONT_DISPLAY)
          .fontWeight(AppTheme.WEIGHT_BOLD)
          .fontColor(AppTheme.TEXT_PRIMARY)
          .maxLines(2)
        Text(`¥${this.gramsText(bean.price)}（¥${this.perGram()}/g）`)
          .fontSize(AppTheme.FONT_CAPTION)
          .fontColor(AppTheme.TEXT_SECONDARY)
        Row({ space: AppTheme.SPACE_SM }) {
          Text(this.categoryLabel(bean.category))
            .fontSize(AppTheme.FONT_TINY)
            .fontColor(AppTheme.TEXT_SECONDARY)
            .padding({ left: AppTheme.SPACE_SM, right: AppTheme.SPACE_SM, top: 2, bottom: 2 })
            .backgroundColor(AppTheme.GAUGE_TRACK)
            .borderRadius(AppTheme.SPACE_SM)
          Text(this.compositionLabel(bean.composition))
            .fontSize(AppTheme.FONT_TINY)
            .fontColor(AppTheme.TEXT_SECONDARY)
            .padding({ left: AppTheme.SPACE_SM, right: AppTheme.SPACE_SM, top: 2, bottom: 2 })
            .backgroundColor(AppTheme.GAUGE_TRACK)
            .borderRadius(AppTheme.SPACE_SM)
        }
        .margin({ top: AppTheme.SPACE_XS })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      this.flavorChips(bean)

      Divider().color(AppTheme.DIVIDER)

      Text($r('app.string.beanStorageSection'))
        .fontSize(AppTheme.FONT_HEADING)
        .fontWeight(AppTheme.WEIGHT_MEDIUM)
        .fontColor(AppTheme.TEXT_PRIMARY)
        .width('100%')

      Row({ space: AppTheme.SPACE_SM }) {
        Text(bean.storageOpened ? $r('app.string.beanStorageOpened') : $r('app.string.beanStorageUnopened'))
          .fontSize(AppTheme.FONT_TINY)
          .fontColor(bean.storageOpened ? AppTheme.ACCENT : AppTheme.TEXT_SECONDARY)
          .padding({ left: AppTheme.SPACE_SM, right: AppTheme.SPACE_SM, top: 2, bottom: 2 })
          .backgroundColor(bean.storageOpened ? AppTheme.ACCENT_SOFT : AppTheme.GAUGE_TRACK)
          .borderRadius(AppTheme.SPACE_SM)
        Text(bean.storageRefrigerated
          ? $r('app.string.beanStorageRefrigerated')
          : $r('app.string.beanStorageUnrefrigerated'))
          .fontSize(AppTheme.FONT_TINY)
          .fontColor(bean.storageRefrigerated ? AppTheme.PEAK : AppTheme.TEXT_SECONDARY)
          .padding({ left: AppTheme.SPACE_SM, right: AppTheme.SPACE_SM, top: 2, bottom: 2 })
          .backgroundColor(bean.storageRefrigerated ? AppTheme.PEAK_SOFT : AppTheme.GAUGE_TRACK)
          .borderRadius(AppTheme.SPACE_SM)
        // 熟成倍率（真实生效的折算系数）。
        Text($r('app.string.beanMaturationFactor',
          BeanRules.maturationFactorText(bean.storageOpened, bean.storageRefrigerated)))
          .fontSize(AppTheme.FONT_TINY)
          .fontWeight(AppTheme.WEIGHT_MEDIUM)
          .fontColor(BeanRules.maturationFactorOf(bean.storageOpened, bean.storageRefrigerated) !== 1
            ? AppTheme.ACCENT : AppTheme.TEXT_SECONDARY)
          .padding({ left: AppTheme.SPACE_SM, right: AppTheme.SPACE_SM, top: 2, bottom: 2 })
          .backgroundColor(BeanRules.maturationFactorOf(bean.storageOpened, bean.storageRefrigerated) !== 1
            ? AppTheme.ACCENT_SOFT : AppTheme.GAUGE_TRACK)
          .borderRadius(AppTheme.SPACE_SM)
      }
      .width('100%')

      Text($r('app.string.beanMaturationFactorHint'))
        .fontSize(AppTheme.FONT_TINY)
        .fontColor(AppTheme.TEXT_TERTIARY)
        .width('100%')

      Text($r('app.string.beanStorageTimeline'))
        .fontSize(AppTheme.FONT_CAPTION)
        .fontColor(AppTheme.TEXT_SECONDARY)
        .width('100%')

      if (bean.storageEvents.length === 0) {
        Text($r('app.string.beanStorageEmpty'))
          .fontSize(AppTheme.FONT_BODY)
          .fontColor(AppTheme.TEXT_TERTIARY)
          .width('100%')
      } else {
        Column({ space: AppTheme.SPACE_SM }) {
          ForEach(this.reversedEvents(bean.storageEvents), (event: StorageEvent, index: number) => {
            Row({ space: AppTheme.SPACE_MD }) {
              Row()
                .width(6)
                .height(6)
                .borderRadius(3)
                .backgroundColor(AppTheme.ACCENT)
                .margin({ top: 6 })
              Column({ space: 2 }) {
                Row({ space: AppTheme.SPACE_XS }) {
                  Text(event.opened ? $r('app.string.beanStorageOpened') :
                    $r('app.string.beanStorageUnopened'))
                    .fontSize(AppTheme.FONT_BODY)
                    .fontColor(AppTheme.TEXT_PRIMARY)
                  Text('·')
                    .fontSize(AppTheme.FONT_BODY)
                    .fontColor(AppTheme.TEXT_TERTIARY)
                  Text(event.refrigerated ? $r('app.string.beanStorageRefrigerated') :
                    $r('app.string.beanStorageUnrefrigerated'))
                    .fontSize(AppTheme.FONT_BODY)
                    .fontColor(AppTheme.TEXT_PRIMARY)
                }
                Text(event.at)
                  .fontSize(AppTheme.FONT_TINY)
                  .fontColor(AppTheme.TEXT_TERTIARY)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
          }, (event: StorageEvent, index: number) => `${event.at}-${index}`)
        }
        .width('100%')
      }

      Divider().color(AppTheme.DIVIDER)

      Text($r('app.string.beanDetailInfo'))
        .fontSize(AppTheme.FONT_HEADING)
        .fontWeight(AppTheme.WEIGHT_MEDIUM)
        .fontColor(AppTheme.TEXT_PRIMARY)
        .width('100%')

      Row() {
        this.detailCell($r('sys.symbol.map'), $r('app.string.beanOriginLabel'),
          this.plainOrDash(bean.origin))
        this.detailCell($r('sys.symbol.thermometer'), $r('app.string.beanRoastLabel'),
          this.roastLabel(bean.roast))
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      Row() {
        this.detailCell($r('sys.symbol.building'), $r('app.string.beanEstateLabel'),
          this.plainOrDash(bean.estate))
        this.processCell(bean)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      Row() {
        this.detailCell($r('sys.symbol.leaf'), $r('app.string.beanVarietyLabel'),
          this.plainOrDash(bean.variety))
        this.detailCell($r('sys.symbol.mountain_2_fill'), $r('app.string.beanAltitudeLabel'),
          this.altitudeText(bean.altitude))
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      Row() {
        this.detailCell($r('sys.symbol.bag'), $r('app.string.roasterLabel'),
          this.plainOrDash(bean.roaster))
        this.detailCell($r('sys.symbol.square_grid_2x2'), $r('app.string.blendComponentsLabel'),
          this.plainOrDash(bean.blendComponents))
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      if (BeanRules.hasExtractionParameters(bean)) {
        Divider().color(AppTheme.DIVIDER)

        Text($r('app.string.beanSectionExtraction'))
          .fontSize(AppTheme.FONT_HEADING)
          .fontWeight(AppTheme.WEIGHT_MEDIUM)
          .fontColor(AppTheme.TEXT_PRIMARY)
          .width('100%')

        Row() {
          this.detailCell($r('sys.symbol.bag'), $r('app.string.beanDoseLabel'),
            this.extractionNumber(bean.doseGrams))
          this.detailCell($r('sys.symbol.cup_fill'), $r('app.string.beanYieldLabel'),
            this.extractionNumber(bean.yieldGrams))
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)

        Row() {
          this.detailCell($r('sys.symbol.clock'), $r('app.string.beanExtractionTimeLabel'),
            this.extractionNumber(bean.extractionSeconds))
          this.detailCell($r('sys.symbol.thermometer'), $r('app.string.beanWaterTempLabel'),
            this.extractionNumber(bean.waterTempC))
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)

        Row() {
          this.detailCell($r('sys.symbol.gearshape'), $r('app.string.beanGrindLabel'),
            this.extractionNumber(bean.grinderSetting))
          this.detailCell($r('sys.symbol.drop'), $r('app.string.beanFlowLabel'),
            this.extractionNumber(bean.flowRate))
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
      }

      Divider().color(AppTheme.DIVIDER)

      Text($r('app.string.beanDetailRoastInfo'))
        .fontSize(AppTheme.FONT_HEADING)
        .fontWeight(AppTheme.WEIGHT_MEDIUM)
        .fontColor(AppTheme.TEXT_PRIMARY)
        .width('100%')

      Row() {
        Text($r('app.string.beanRoastDateLabel'))
          .fontSize(AppTheme.FONT_BODY)
          .fontColor(AppTheme.TEXT_PRIMARY)
          .layoutWeight(1)
        Text($r('app.string.beanDateDisplay', BeanRules.dateParts(bean.roastDate)[0],
          BeanRules.dateParts(bean.roastDate)[1], BeanRules.dateParts(bean.roastDate)[2]))
          .fontSize(AppTheme.FONT_BODY)
          .fontColor(AppTheme.TEXT_SECONDARY)
      }
      .width('100%')

      BeanStageBar({
        roastDate: bean.roastDate,
        restDays: bean.restDays,
        peakDays: bean.peakDays,
        opened: bean.storageOpened,
        refrigerated: bean.storageRefrigerated,
        showSegmentLabels: true,
        showStageName: true
      })
    }
    .width('100%')
    .padding(AppTheme.CARD_PADDING)
    .backgroundColor(AppTheme.CARD_BG)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  bottomBar(bean: Bean) {
    Row({ space: AppTheme.SPACE_MD }) {
      Column({ space: 2 }) {
        Text($r('app.string.beanDetailRemain', this.gramsText(BeanRules.remainOf(bean))))
          .fontSize(AppTheme.FONT_TITLE)
          .fontWeight(AppTheme.WEIGHT_MEDIUM)
          .fontColor(AppTheme.TEXT_PRIMARY)
        Text($r('app.string.beanDetailTotal', this.gramsText(bean.grams)))
          .fontSize(AppTheme.FONT_CAPTION)
          .fontColor(AppTheme.TEXT_TERTIARY)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Button($r('app.string.beanDetailBrew'))
        .height(AppTheme.RECOMMENDED_TOUCH)
        .padding({ left: AppTheme.SPACE_XL, right: AppTheme.SPACE_XL })
        .fontSize(AppTheme.FONT_TITLE)
        .fontWeight(AppTheme.WEIGHT_MEDIUM)
        .fontColor(AppTheme.ON_ACCENT)
        .backgroundColor(AppTheme.ACCENT)
        .borderRadius(AppTheme.RECOMMENDED_TOUCH / 2)
        .onClick(() => {
          AppNav.push(AppRoutes.COFFEE_LOG_ADD, bean.id);
        })
    }
    .width('100%')
    .padding({
      left: AppTheme.PAGE_PADDING,
      right: AppTheme.PAGE_PADDING,
      top: AppTheme.SPACE_MD,
      bottom: this.bottomInset() + AppTheme.SPACE_MD
    })
    .backgroundColor(AppTheme.CARD_BG)
    .borderRadius({ topLeft: AppTheme.SHEET_RADIUS, topRight: AppTheme.SHEET_RADIUS })
  }

  @Builder
  deductHandle() {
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
  deductSheet() {
    Stack({ alignContent: Alignment.Bottom }) {
      Row()
        .width('100%')
        .height('100%')
        .backgroundColor(AppTheme.SCRIM)
        .onClick(() => {
          this.deductVisible = false;
        })

      Column({ space: AppTheme.SPACE_MD }) {
        this.deductHandle()
        Row({ space: AppTheme.SPACE_SM }) {
          Text($r('app.string.beanDeductTitle'))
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
          .accessibilityText($r('app.string.cancelTitle'))
          .onClick(() => {
            this.deductVisible = false;
          })
        }
        .width('100%')

        Text($r('app.string.beanDeductHint'))
          .fontSize(AppTheme.FONT_TINY)
          .fontColor(AppTheme.TEXT_TERTIARY)
          .width('100%')

        Row({ space: AppTheme.SPACE_SM }) {
          Text($r('app.string.beanRemainShort', this.gramsText(this.deductRemain())))
            .fontSize(AppTheme.FONT_BODY)
            .fontColor(AppTheme.TEXT_SECONDARY)
            .layoutWeight(1)
          Text($r('app.string.beanDeductAmount'))
            .fontSize(AppTheme.FONT_BODY)
            .fontColor(AppTheme.TEXT_PRIMARY)
          TextInput({ text: this.deductText, placeholder: '18' })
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
              this.deductText = this.gramsInput(text);
            })
          Text('g')
            .fontSize(AppTheme.FONT_CAPTION)
            .fontColor(AppTheme.TEXT_TERTIARY)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text($r('app.string.beanDeductAfter',
          this.gramsText(Math.max(0, this.deductRemain() - this.deductValue()))))
          .fontSize(AppTheme.FONT_CAPTION)
          .fontColor(AppTheme.ACCENT)
          .width('100%')

        Row({ space: AppTheme.SPACE_MD }) {
          Button($r('app.string.cancelTitle'))
            .layoutWeight(1)
            .height(AppTheme.RECOMMENDED_TOUCH)
            .fontColor(AppTheme.TEXT_PRIMARY)
            .backgroundColor(AppTheme.GAUGE_TRACK)
            .borderRadius(AppTheme.RECOMMENDED_TOUCH / 2)
            .onClick(() => {
              this.deductVisible = false;
            })
          Button($r('app.string.beanDeductConfirm'))
            .layoutWeight(1)
            .height(AppTheme.RECOMMENDED_TOUCH)
            .fontColor(AppTheme.ON_ACCENT)
            .backgroundColor(AppTheme.ACCENT)
            .borderRadius(AppTheme.RECOMMENDED_TOUCH / 2)
            .onClick(() => {
              this.confirmDeduct();
            })
        }
        .width('100%')
      }
      .width('100%')
      .padding({
        left: AppTheme.PAGE_PADDING,
        right: AppTheme.PAGE_PADDING,
        top: AppTheme.SPACE_SM,
        bottom: this.bottomInset() + AppTheme.SPACE_LG
      })
      .backgroundColor(AppTheme.CARD_BG)
      .borderRadius({ topLeft: AppTheme.SHEET_RADIUS, topRight: AppTheme.SHEET_RADIUS })
      .transition(TransitionEffect.move(TransitionEdge.BOTTOM)
        .animation({ duration: 250, curve: Curve.EaseOut }))
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  missingContent() {
    Column({ space: AppTheme.SPACE_MD }) {
      Row() {
        this.backButton()
        Blank()
      }
      .width('100%')
      .padding({ left: AppTheme.PAGE_PADDING, right: AppTheme.PAGE_PADDING, top: this.topInset() })

      Blank()
      Text($r('app.string.beanDetailMissing'))
        .fontSize(AppTheme.FONT_BODY)
        .fontColor(AppTheme.TEXT_SECONDARY)
      Blank()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppTheme.BG)
  }

  @Builder
  pageContent() {
    if (this.bean === null) {
      this.missingContent()
    } else {
      Stack({ alignContent: Alignment.Bottom }) {
        Scroll() {
          Column() {
            this.hero(this.shownBean())
            this.content(this.shownBean())
          }
          .width('100%')
          .padding({ bottom: 120 })
        }
        .width('100%')
        .height('100%')
        .scrollBar(BarState.Off)
        .align(Alignment.TopStart)
        .backgroundColor(AppTheme.BG)

        this.bottomBar(this.shownBean())
      }
      .width('100%')
      .height('100%')
      .backgroundColor(AppTheme.BG)
    }
  }

  build() {
    HdsNavDestination() {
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
      .bindContentCover(this.deductVisible, this.deductSheet, {
        backgroundColor: Color.Transparent,
        modalTransition: ModalTransition.NONE,
        onDisappear: () => {
          this.deductVisible = false;
        }
      })
    }
    .hideTitleBar(true)
    .systemTransition(NavigationSystemTransitionType.SLIDE_RIGHT)
    .backgroundColor(AppTheme.BG)
  }
}
