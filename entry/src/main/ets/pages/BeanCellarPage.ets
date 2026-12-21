import { AppNav, AppRoutes } from '../common/AppRoutes';
import { AppTheme, alphaColor } from '../common/AppTheme';
import { GlassCapsule } from '../components/GlassCapsule';
import { Bean, BeanRules, BeanStage, RoastLevel } from '../domain/bean';
import { BeanCatalog, BeanVersionIndex } from '../domain/bean-catalog';
import { BeanVM } from '../viewmodels/BeanVM';
import { BeanImageService } from '../services/bean-image';

const VIEW_STACK: number = 0;
const VIEW_SHELF: number = 1;
/** 视图分段控件的内边距与尺寸（高度 = 40vp 触摸区 + 上下内边距）。 */
const SEGMENT_PADDING: number = 3;
const SEGMENT_WIDTH: number = AppTheme.MIN_TOUCH * 2 + SEGMENT_PADDING * 2;
const SEGMENT_HEIGHT: number = AppTheme.MIN_TOUCH + SEGMENT_PADDING * 2;
const SEGMENT_RADIUS: number = SEGMENT_HEIGHT / 2;
/** 叠放 -> 展开所需的手指滚动距离（vp）；页面底部同时预留同等行程。 */
const STACK_EXPAND_DISTANCE: number = 160;

const FILTER_OPENED: number = 0;
const FILTER_COMPOSITION: number = 1;
const FILTER_ROAST: number = 2;

/** 当前本地自然日零点，供熟成计算复用同一个日期实例。 */
function localToday(): Date {
  const now: Date = new Date();
  return new Date(now.getFullYear(), now.getMonth(), now.getDate());
}

/** 堆叠卡片的位移动画承载层：@Prop 变化会重新布局，配合 animateTo 产生展开动画。 */
@Component
struct StackOffsetCard {
  @Prop offsetY: number = 0;
  /** 叠放景深：后排略小，展开进度到 1 时回到 1.0。 */
  @Prop depthScale: number = 1;
  @BuilderParam content: () => void = this.emptyContent;

  @Builder
  emptyContent() {
  }

  build() {
    Column() {
      this.content()
    }
    .width('100%')
    .offset({ y: this.offsetY })
    .scale({ x: this.depthScale, y: this.depthScale })
    .transition(TransitionEffect.OPACITY.animation({ duration: 200, curve: Curve.EaseOut }))
  }
}

/**
 * 豆仓首页（与设备列表同级的根页面）。
 *
 * 两种视图：
 * - 堆叠（默认）：按货架顺序叠放的彩色豆袋卡片，露出每包的头行，最下方完整展示；
 * - 书架：三列豆袋 + 货架横线，适合快速浏览。
 * 顶部为视图切换、排序与三组筛选；不再放新鲜度统计卡。
 */
@Component
export struct BeanCellarPage {
  @StorageProp('beanRevision') @Watch('onBeanRevision') beanRevision: number = 0;
  @StorageProp('safeAreaTopPx') safeAreaTopPx: number = 0;
  @State private viewMode: number = VIEW_SHELF;
  @State private sortMode: number = BeanCatalog.SORT_RECENT;
  @State private filterOpened: number = 0;
  @State private filterComposition: number = 0;
  @State private filterRoast: number = 0;
  @State private beans: Bean[] = [];
  @State private allBeans: Bean[] = [];
  @State private dayKey: string = BeanRules.todayKey();
  @State private stackProgress: number = 0;
  @State private stackAnimating: boolean = false;
  private today: Date = localToday();
  private versionIndex: BeanVersionIndex = new BeanVersionIndex();
  private stackSnapping: boolean = false;
  private lastStackOffset: number = -1;
  private syncedRaw: string = '';
  private hasSynced: boolean = false;
  private pageScroller: Scroller = new Scroller();
  private deleting: boolean = false;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.syncBeans();
  }

  aboutToDisappear(): void {
    this.disposed = true;
  }

  /** 仅保留版本监听作为刷新信号；数据与版本同变时只同步/解码一次。 */
  onBeanRevision(): void {
    this.syncBeans();
  }

  /** 跨日时更新日期实例与 dayKey；卡片键含日期，熟成阶段/天数随日期重新渲染。 */
  private refreshDay(): void {
    const today: Date = localToday();
    const key: string = BeanRules.makeDateKey(today.getFullYear(), today.getMonth() + 1,
      today.getDate());
    if (key !== this.dayKey) {
      this.today = today;
      this.dayKey = key;
    }
  }

  /** 熟成计算统一复用 refreshDay 维护的日期实例，渲染期间不重复解析/取时间。 */
  private todayDate(): Date {
    return this.today;
  }

  /**
   * 同步豆仓数据：可见性、删除、版本变化都走同一入口。
   * 原文未变化时直接返回，不重复解码/排序，也不触发卡片重建。
   */
  syncBeans(): void {
    this.refreshDay();
    const raw: string = BeanVM.rawData();
    if (this.hasSynced && raw === this.syncedRaw) {
      return;
    }
    this.hasSynced = true;
    this.syncedRaw = raw;
    this.allBeans = BeanVM.beans();
    this.versionIndex.update(raw, this.allBeans);
    this.applyFilters();
  }

  private applyFilters(): void {
    this.beans = BeanCatalog.select(this.allBeans, this.sortMode, this.filterOpened,
      this.filterComposition, this.filterRoast);
  }

  private selectView(mode: number): void {
    if (this.viewMode === mode) {
      return;
    }
    this.refreshDay();
    // 选中滑块与两个视图的交叉淡入跟随同一次 220ms 过渡。
    this.getUIContext().animateTo({ duration: 220, curve: Curve.EaseOut }, () => {
      this.viewMode = mode;
    });
    // 切换视图时回到顶部并复位堆叠进度。
    this.stackProgress = 0;
    this.stackAnimating = false;
    this.stackSnapping = false;
    this.lastStackOffset = -1;
    this.pageScroller.scrollTo({ xOffset: 0, yOffset: 0, animation: false });
  }

  /** 分段控件的选中下标（书架在左、堆叠在右），滑块用它算位移。 */
  private viewIndex(): number {
    return this.viewMode === VIEW_SHELF ? 0 : 1;
  }

  /** 叠放时后排卡片轻微缩小；展开进度越高越接近原尺寸（配合 animateTo 补间）。 */
  private cardDepthScale(index: number): number {
    const depth: number = Math.min(index, 4);
    return 1 - 0.015 * depth * (1 - this.stackProgress);
  }

  private stackStep(): number {
    const expandedStep: number = AppTheme.BEAN_CARD_HEIGHT + AppTheme.SPACE_MD;
    return BeanCatalog.stackStepAt(this.stackProgress, AppTheme.BEAN_CARD_STEP, expandedStep);
  }

  private stackHeight(): number {
    return AppTheme.BEAN_CARD_HEIGHT + (this.beans.length - 1) * this.stackStep();
  }

  /** 滚动距离直接映射为展开进度，卡片间距随手指连续变化。 */
  private onStackScroll(): void {
    if (this.viewMode !== VIEW_STACK || this.stackSnapping) {
      return;
    }
    const offset: number = this.pageScroller.currentOffset().yOffset;
    if (this.lastStackOffset < 0) {
      this.lastStackOffset = offset;
      return;
    }
    const delta: number = offset - this.lastStackOffset;
    this.lastStackOffset = offset;
    if (Math.abs(delta) < 0.01) {
      return;
    }
    const next: number = BeanCatalog.nextStackProgress(this.stackProgress, delta,
      STACK_EXPAND_DISTANCE);
    if (Math.abs(next - this.stackProgress) > 0.0005) {
      this.stackProgress = next;
    }
  }

  private animateStackProgress(target: number): void {
    if (this.stackSnapping || Math.abs(target - this.stackProgress) < 0.001) {
      return;
    }
    this.stackSnapping = true;
    this.stackAnimating = true;
    this.getUIContext().animateTo({
      duration: 280,
      curve: Curve.FastOutSlowIn,
      onFinish: () => {
        this.stackSnapping = false;
        this.stackAnimating = false;
        // 吸附动画改变了内容高度，重置基准，避免下一次手势跳变。
        this.lastStackOffset = this.pageScroller.currentOffset().yOffset;
      }
    }, () => {
      this.stackProgress = target;
    });
  }

  private onPageScrollStop(): void {
    this.refreshDay();
    if (this.viewMode !== VIEW_STACK || this.stackSnapping) {
      return;
    }
    this.animateStackProgress(BeanCatalog.stackSnapTarget(this.stackProgress));
  }

  private toggleStack(): void {
    this.animateStackProgress(this.stackProgress >= 0.5 ? 0 : 1);
  }

  private selectSort(mode: number): void {
    if (this.sortMode === mode) {
      return;
    }
    this.sortMode = mode;
    this.applyFilters();
  }

  private selectFilter(kind: number, value: number): void {
    if (kind === FILTER_OPENED) {
      if (this.filterOpened === value) {
        return;
      }
      this.filterOpened = value;
    } else if (kind === FILTER_COMPOSITION) {
      if (this.filterComposition === value) {
        return;
      }
      this.filterComposition = value;
    } else {
      if (this.filterRoast === value) {
        return;
      }
      this.filterRoast = value;
    }
    this.applyFilters();
  }

  private clearFilters(): void {
    if (this.filterOpened === 0 && this.filterComposition === 0 && this.filterRoast === 0) {
      return;
    }
    this.filterOpened = 0;
    this.filterComposition = 0;
    this.filterRoast = 0;
    this.applyFilters();
  }

  private readyCount(): number {
    return BeanCatalog.countReady(this.allBeans, this.todayDate());
  }

  private sortLabel(): Resource {
    if (this.sortMode === BeanCatalog.SORT_ROAST_DATE) {
      return $r('app.string.sortRoastDate');
    }
    if (this.sortMode === BeanCatalog.SORT_REMAINING) {
      return $r('app.string.sortRemaining');
    }
    return $r('app.string.sortRecent');
  }

  private filterLabel(kind: number): ResourceStr {
    if (kind === FILTER_OPENED) {
      if (this.filterOpened === 1) {
        return $r('app.string.beanStorageOpened');
      }
      if (this.filterOpened === 2) {
        return $r('app.string.beanStorageUnopened');
      }
      return $r('app.string.filterOpenedLabel');
    }
    if (kind === FILTER_COMPOSITION) {
      if (this.filterComposition === 1) {
        return $r('app.string.compositionSoe');
      }
      if (this.filterComposition === 2) {
        return $r('app.string.compositionBlend');
      }
      return $r('app.string.filterCompositionLabel');
    }
    if (this.filterRoast === 0) {
      return $r('app.string.filterRoastLabel');
    }
    return this.roastLabel(this.filterRoast - 1);
  }

  private filterMenu(kind: number): MenuElement[] {
    if (kind === FILTER_OPENED) {
      return [
        {
          value: $r('app.string.beanFilterAll'),
          action: () => {
            this.selectFilter(kind, 0);
          }
        },
        {
          value: $r('app.string.beanStorageOpened'),
          action: () => {
            this.selectFilter(kind, 1);
          }
        },
        {
          value: $r('app.string.beanStorageUnopened'),
          action: () => {
            this.selectFilter(kind, 2);
          }
        }
      ];
    }
    if (kind === FILTER_COMPOSITION) {
      return [
        {
          value: $r('app.string.beanFilterAll'),
          action: () => {
            this.selectFilter(kind, 0);
          }
        },
        {
          value: $r('app.string.compositionSoe'),
          action: () => {
            this.selectFilter(kind, 1);
          }
        },
        {
          value: $r('app.string.compositionBlend'),
          action: () => {
            this.selectFilter(kind, 2);
          }
        }
      ];
    }
    const items: MenuElement[] = [
      {
        value: $r('app.string.beanFilterAll'),
        action: () => {
          this.selectFilter(kind, 0);
        }
      }
    ];
    for (let value = 0; value < 5; value++) {
      items.push({
        value: this.roastLabel(value),
        action: () => {
          this.selectFilter(kind, value + 1);
        }
      });
    }
    return items;
  }

  private sortMenu(): MenuElement[] {
    return [
      {
        value: $r('app.string.sortRecent'),
        action: () => {
          this.selectSort(BeanCatalog.SORT_RECENT);
        }
      },
      {
        value: $r('app.string.sortRoastDate'),
        action: () => {
          this.selectSort(BeanCatalog.SORT_ROAST_DATE);
        }
      },
      {
        value: $r('app.string.sortRemaining'),
        action: () => {
          this.selectSort(BeanCatalog.SORT_REMAINING);
        }
      }
    ];
  }

  private topInset(): number {
    if (this.safeAreaTopPx <= 0) {
      return AppTheme.SPACE_LG;
    }
    return this.getUIContext().px2vp(this.safeAreaTopPx) + AppTheme.SPACE_LG;
  }

  private toast(message: Resource): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message });
    } catch (error) {
      // Toast 属于可选反馈。
    }
  }

  private addBean(): void {
    AppNav.push(AppRoutes.BEAN_EDIT, '');
  }

  private openBean(bean: Bean): void {
    AppNav.push(AppRoutes.BEAN_DETAIL, bean.id);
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
    // 删除成功后的数据变化由版本监听统一刷新，这里不重复同步。
    this.toast($r('app.string.beanDeleted'));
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

  private compositionLabel(composition: number): Resource {
    return composition === 0 ? $r('app.string.compositionSoe') : $r('app.string.compositionBlend');
  }

  private paletteColor(index: number): string {
    return AppTheme.BEAN_PALETTE[index % AppTheme.BEAN_PALETTE.length];
  }

  private effectiveStage(bean: Bean): number {
    return BeanRules.effectiveStageOf(bean, this.todayDate());
  }

  private stageLabel(bean: Bean): Resource {
    if (bean.storageRefrigerated) {
      return $r('app.string.beanStageFrozen');
    }
    const stage: number = this.effectiveStage(bean);
    if (stage === BeanStage.RESTING) {
      return $r('app.string.beanStageRestingPeriod');
    }
    if (stage === BeanStage.PEAK) {
      return $r('app.string.beanStageFlavorPeriod');
    }
    return $r('app.string.beanStageDeclinePeriod');
  }

  private stageIcon(bean: Bean): Resource {
    if (bean.storageRefrigerated) {
      return $r('sys.symbol.snowflake');
    }
    const stage: number = this.effectiveStage(bean);
    if (stage === BeanStage.RESTING) {
      return $r('sys.symbol.hourglass');
    }
    if (stage === BeanStage.PEAK) {
      return $r('sys.symbol.cup_fill');
    }
    return $r('sys.symbol.leaf');
  }

  private maturationDetail(bean: Bean): Resource {
    if (bean.storageRefrigerated) {
      return $r('app.string.beanMaturationPaused');
    }
    const now: Date = this.todayDate();
    const stage: number = BeanRules.effectiveStageOf(bean, now);
    if (stage === BeanStage.RESTING) {
      return $r('app.string.beanRestApprox',
        Math.max(0, Math.ceil(BeanRules.effectiveDaysToRestEnd(bean, now))));
    }
    if (stage === BeanStage.PEAK) {
      return $r('app.string.beanPeakApprox',
        Math.max(0, Math.ceil(BeanRules.effectiveDaysToPeakEnd(bean, now))));
    }
    return $r('app.string.beanDeclineApprox',
      Math.max(0, Math.ceil(0 - BeanRules.effectiveDaysToPeakEnd(bean, now))));
  }

  private effectiveDayText(bean: Bean): string {
    const days: number = BeanRules.effectiveAgeDays(bean, this.todayDate());
    return Number.isInteger(days) ? days.toString() : days.toFixed(1);
  }

  private normalizeNumber(value: number): number {
    if (!Number.isFinite(value)) {
      return 0;
    }
    return Number(value.toPrecision(12));
  }

  private gramsText(value: number): string {
    return `${this.normalizeNumber(value)}`;
  }

  @Builder
  header() {
    Column({ space: AppTheme.SPACE_SM }) {
      Row({ space: AppTheme.SPACE_SM }) {
        Text($r('app.string.beanCellarTitle'))
          .fontSize(AppTheme.FONT_DISPLAY)
          .fontWeight(AppTheme.WEIGHT_BOLD)
          .fontColor(AppTheme.TEXT_PRIMARY)
          .layoutWeight(1)

        Row({ space: AppTheme.SPACE_SM }) {
          // 视图分段控件：系统沉浸材质做底、选中圆滑块滑动跟随（docs/design.md 3.4）。
          GlassCapsule({
            fixedWidth: SEGMENT_WIDTH,
            capsuleHeight: SEGMENT_HEIGHT,
            capsuleRadius: SEGMENT_RADIUS,
            floating: true
          }) {
            Stack({ alignContent: Alignment.Start }) {
              // 选中滑块：位移由 viewIndex() 决定，animateTo 负责滑动补间。
              Row()
                .width(AppTheme.MIN_TOUCH)
                .height(AppTheme.MIN_TOUCH)
                .borderRadius(AppTheme.MIN_TOUCH / 2)
                .backgroundColor(AppTheme.ACCENT)
                .offset({ x: SEGMENT_PADDING + this.viewIndex() * AppTheme.MIN_TOUCH })

              Row() {
                this.viewButton(VIEW_SHELF, $r('app.string.beanViewShelf'), $r('sys.symbol.bookshelf'))
                this.viewButton(VIEW_STACK, $r('app.string.beanViewStack'), $r('sys.symbol.rectangle_stack'))
              }
              .padding(SEGMENT_PADDING)
            }
            .width('100%')
            .height('100%')
          }

          GlassCapsule({
            fixedWidth: AppTheme.RECOMMENDED_TOUCH,
            capsuleHeight: AppTheme.RECOMMENDED_TOUCH,
            capsuleRadius: AppTheme.RECOMMENDED_TOUCH / 2,
            floating: true
          }) {
            Stack() {
              SymbolGlyph($r('sys.symbol.layout_up_down'))
                .fontSize(AppTheme.ICON_MD)
                .fontColor([AppTheme.TEXT_PRIMARY])
            }
            .width('100%')
            .height('100%')
            .accessibilityText($r('app.string.sortTitle'))
            .bindMenu(this.sortMenu())
          }
        }
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: AppTheme.SPACE_XS }) {
        Text($r('app.string.beanShelfCount', this.allBeans.length))
          .fontSize(AppTheme.FONT_CAPTION)
          .fontColor(AppTheme.TEXT_SECONDARY)
        Text('·')
          .fontSize(AppTheme.FONT_CAPTION)
          .fontColor(AppTheme.TEXT_TERTIARY)
        Text($r('app.string.beanReadyCount', this.readyCount()))
          .fontSize(AppTheme.FONT_CAPTION)
          .fontColor(AppTheme.TEXT_SECONDARY)
        Text('·')
          .fontSize(AppTheme.FONT_CAPTION)
          .fontColor(AppTheme.TEXT_TERTIARY)
        Text(this.sortLabel())
          .fontSize(AppTheme.FONT_CAPTION)
          .fontColor(AppTheme.TEXT_SECONDARY)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: AppTheme.SPACE_SM }) {
        this.filterPill(FILTER_OPENED, $r('sys.symbol.archivebox'))
        this.filterPill(FILTER_COMPOSITION, $r('sys.symbol.nosign'))
        this.filterPill(FILTER_ROAST, $r('sys.symbol.flame'))
      }
      .width('100%')
      .margin({ top: AppTheme.SPACE_XS })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  viewButton(mode: number, label: Resource, icon: Resource) {
    Stack() {
      SymbolGlyph(icon)
        .fontSize(AppTheme.ICON_MD)
        .fontColor([this.viewMode === mode ? AppTheme.ON_ACCENT : AppTheme.TEXT_SECONDARY])
    }
    .width(AppTheme.MIN_TOUCH)
    .height(AppTheme.MIN_TOUCH)
    .borderRadius(AppTheme.MIN_TOUCH / 2)
    .accessibilityText(label)
    .onClick(() => {
      this.selectView(mode);
    })
  }

  @Builder
  filterPill(kind: number, icon: Resource) {
    GlassCapsule({
      capsuleHeight: AppTheme.FIELD_HEIGHT,
      capsuleRadius: AppTheme.CHIP_RADIUS,
      weight: 1
    }) {
      Row({ space: AppTheme.SPACE_XS }) {
        SymbolGlyph(icon)
          .fontSize(AppTheme.ICON_SM)
          .fontColor([AppTheme.TEXT_SECONDARY])
        Text(this.filterLabel(kind))
          .fontSize(AppTheme.FONT_CAPTION)
          .fontColor(AppTheme.TEXT_PRIMARY)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(AppTheme.FONT_TINY)
          .fontColor([AppTheme.TEXT_TERTIARY])
      }
      .width('100%')
      .height('100%')
      .padding({ left: AppTheme.SPACE_MD, right: AppTheme.SPACE_SM })
      .bindMenu(this.filterMenu(kind))
    }
  }

  @Builder
  stagePill(bean: Bean) {
    Row({ space: AppTheme.SPACE_XS }) {
      SymbolGlyph(this.stageIcon(bean))
        .fontSize(AppTheme.FONT_TINY)
        .fontColor([AppTheme.ON_BEAN_CARD])
      Text(this.stageLabel(bean))
        .fontSize(AppTheme.FONT_TINY)
        .fontColor(AppTheme.ON_BEAN_CARD)
    }
    .padding({ left: AppTheme.SPACE_SM, right: AppTheme.SPACE_SM, top: 3, bottom: 3 })
    .backgroundColor(alphaColor('#000000', 0.24))
    .borderRadius(AppTheme.SPACE_SM)
  }

  @Builder
  dayRing(bean: Bean) {
    Stack() {
      Progress({
        value: BeanRules.effectiveAgeDays(bean, this.todayDate()),
        total: Math.max(1, bean.restDays + Math.max(1, bean.peakDays) + BeanRules.DECLINE_DAYS),
        type: ProgressType.Ring
      })
        .width(62)
        .height(62)
        .color(AppTheme.ON_BEAN_CARD)
        .backgroundColor(alphaColor(AppTheme.ON_BEAN_CARD, 0.24))
        .style({ strokeWidth: 5 })
      Text(this.effectiveDayText(bean))
        .fontSize(AppTheme.FONT_TITLE)
        .fontWeight(AppTheme.WEIGHT_MEDIUM)
        .fontColor(AppTheme.ON_BEAN_CARD)
    }
    .width(62)
    .height(62)
  }

  /** 熟成倍率胶囊：与阶段胶囊同一视觉语言（深色半透明底）。 */
  @Builder
  factorPill(bean: Bean) {
    Text($r('app.string.beanMaturationFactor',
      BeanRules.maturationFactorText(bean.storageOpened, bean.storageRefrigerated)))
      .fontSize(AppTheme.FONT_TINY)
      .fontWeight(AppTheme.WEIGHT_MEDIUM)
      .fontColor(AppTheme.ON_BEAN_CARD)
      .padding({ left: AppTheme.SPACE_SM, right: AppTheme.SPACE_SM, top: 3, bottom: 3 })
      .backgroundColor(alphaColor('#000000', 0.24))
      .borderRadius(AppTheme.SPACE_SM)
  }

  @Builder
  storageLine(bean: Bean) {
    Row({ space: AppTheme.SPACE_XS }) {
      Text(bean.storageOpened ? $r('app.string.beanStorageOpened') : $r('app.string.beanStorageUnopened'))
        .fontSize(AppTheme.FONT_TINY)
        .fontColor(alphaColor(AppTheme.ON_BEAN_CARD, 0.78))
      Text('·')
        .fontSize(AppTheme.FONT_TINY)
        .fontColor(alphaColor(AppTheme.ON_BEAN_CARD, 0.6))
      Text(bean.storageRefrigerated ? $r('app.string.beanFrozen') : $r('app.string.beanRoomTemp'))
        .fontSize(AppTheme.FONT_TINY)
        .fontColor(alphaColor(AppTheme.ON_BEAN_CARD, 0.78))
      Text('·')
        .fontSize(AppTheme.FONT_TINY)
        .fontColor(alphaColor(AppTheme.ON_BEAN_CARD, 0.6))
      Text($r('app.string.beanRemainInline', this.gramsText(BeanRules.remainOf(bean))))
        .fontSize(AppTheme.FONT_TINY)
        .fontColor(alphaColor(AppTheme.ON_BEAN_CARD, 0.78))
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  stackBag(bean: Bean) {
    if (bean.imageUri.length > 0) {
      Image(bean.imageUri)
        .width(104)
        .height(130)
        .objectFit(BeanImageService.isCutout(bean.imageUri) ? ImageFit.Contain : ImageFit.Cover)
        .borderRadius(BeanImageService.isCutout(bean.imageUri) ? 0 : AppTheme.SPACE_MD)
    } else {
      Stack() {
        SymbolGlyph($r('sys.symbol.bag'))
          .fontSize(AppTheme.FONT_DISPLAY)
          .fontColor([alphaColor(AppTheme.ON_BEAN_CARD, 0.85)])
      }
      .width(104)
      .height(116)
      .backgroundColor(alphaColor(AppTheme.ON_BEAN_CARD, 0.10))
      .border({ width: 1, color: alphaColor(AppTheme.ON_BEAN_CARD, 0.16) })
      .borderRadius(AppTheme.SPACE_MD)
    }
  }

  @Builder
  stackCard(bean: Bean, index: number) {
    Stack({ alignContent: Alignment.TopStart }) {
      // 光泽层：顶部提亮、底部轻压暗，避免纯色平铺；不参与命中测试。
      Column()
        .width('100%')
        .height('100%')
        .linearGradient({
          angle: 160,
          colors: [['#24FFFFFF', 0], ['#00000000', 0.55], [alphaColor('#000000', 0.20), 1]]
        })
        .hitTestBehavior(HitTestMode.None)

      this.stackCardContent(bean, index)
    }
    .width('100%')
    .height(AppTheme.BEAN_CARD_HEIGHT)
    .backgroundColor(this.paletteColor(index))
    .borderRadius(AppTheme.CARD_RADIUS)
    .clip(true)
    .border({ width: 1, color: alphaColor('#FFFFFF', 0.16) })
    .shadow({ radius: 18, color: alphaColor('#000000', 0.20), offsetY: 6 })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: AppTheme.PRESS_SCALE })
    .accessibilityText(bean.name)
    .gesture(LongPressGesture().onAction(() => {
      this.confirmDelete(bean);
    }))
    .onClick(() => {
      this.openBean(bean);
    })
  }

  @Builder
  stackCardContent(bean: Bean, index: number) {
    Column({ space: AppTheme.SPACE_XS }) {
      Row({ space: AppTheme.SPACE_XS }) {
        if (bean.roaster.length > 0) {
          Text(bean.roaster)
            .fontSize(AppTheme.FONT_TINY)
            .fontColor(alphaColor(AppTheme.ON_BEAN_CARD, 0.8))
            .maxLines(1)
            .layoutWeight(1)
        } else {
          Blank()
        }
        if (BeanRules.maturationFactorOf(bean.storageOpened, bean.storageRefrigerated) !== 1) {
          this.factorPill(bean)
        }
        this.stagePill(bean)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: AppTheme.SPACE_SM }) {
        Column({ space: AppTheme.SPACE_XS }) {
          Text(bean.name)
            .fontSize(AppTheme.FONT_HEADING)
            .fontWeight(AppTheme.WEIGHT_BOLD)
            .fontColor(AppTheme.ON_BEAN_CARD)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          Row({ space: AppTheme.SPACE_XS }) {
            Text(this.compositionLabel(bean.composition))
              .fontSize(AppTheme.FONT_TINY)
              .fontColor(alphaColor(AppTheme.ON_BEAN_CARD, 0.8))
            Text('·')
              .fontSize(AppTheme.FONT_TINY)
              .fontColor(alphaColor(AppTheme.ON_BEAN_CARD, 0.6))
            Text(this.roastLabel(bean.roast))
              .fontSize(AppTheme.FONT_TINY)
              .fontColor(alphaColor(AppTheme.ON_BEAN_CARD, 0.8))
          }

          Blank()

          Row({ space: AppTheme.SPACE_MD }) {
            this.dayRing(bean)
            Column({ space: 2 }) {
              Text(this.maturationDetail(bean))
                .fontSize(AppTheme.FONT_CAPTION)
                .fontColor(AppTheme.ON_BEAN_CARD)
                .maxLines(1)
              this.storageLine(bean)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        this.stackBag(bean)
      }
      .width('100%')
      .layoutWeight(1)
      .alignItems(VerticalAlign.Top)
    }
    .width('100%')
    .height('100%')
    .padding(AppTheme.CARD_PADDING)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  stackView() {
    Stack({ alignContent: Alignment.TopStart }) {
      ForEach(this.beans, (bean: Bean, index: number) => {
        StackOffsetCard({
          offsetY: index * this.stackStep(),
          depthScale: this.cardDepthScale(index)
        }) {
          this.stackCard(bean, index)
        }
      }, (bean: Bean, index: number) => this.versionIndex.cardKey(bean.id, this.dayKey, index))
    }
    .width('100%')
    .height(this.stackHeight())
    .transition(TransitionEffect.OPACITY.animation({ duration: 200, curve: Curve.EaseOut }))
  }

  @Builder
  shelfBag(bean: Bean, index: number) {
    Stack({ alignContent: Alignment.TopStart }) {
      if (bean.imageUri.length > 0) {
        Image(bean.imageUri)
          .width('100%')
          .height('100%')
          .objectFit(BeanImageService.isCutout(bean.imageUri) ? ImageFit.Contain : ImageFit.Cover)
      } else {
        // 默认豆袋：色块 + 白色标签，给书架视图一点实体质感。
        Stack({ alignContent: Alignment.TopStart }) {
          // 光泽层：顶部提亮 + 底部压暗，和堆叠卡同一套处理。
          Column()
            .width('100%')
            .height('100%')
            .linearGradient({
              angle: 160,
              colors: [['#24FFFFFF', 0], ['#00000000', 0.55], [alphaColor('#000000', 0.18), 1]]
            })
            .hitTestBehavior(HitTestMode.None)

          Column() {
            // 豆袋顶部封条
            Row()
              .width('100%')
              .height(14)
              .backgroundColor(alphaColor(AppTheme.ON_BEAN_CARD, 0.18))

            // 白色标签
            Column({ space: 3 }) {
              Text(bean.name)
                .fontSize(AppTheme.FONT_TINY)
                .fontWeight(AppTheme.WEIGHT_MEDIUM)
                .fontColor(AppTheme.TEXT_PRIMARY)
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .textAlign(TextAlign.Center)
              Text(this.roastLabel(bean.roast))
                .fontSize(AppTheme.FONT_TINY)
                .fontColor(AppTheme.TEXT_TERTIARY)
            }
            .width('84%')
            .padding({ left: 6, right: 6, top: 6, bottom: 6 })
            .backgroundColor(alphaColor('#FFFFFF', 0.94))
            .borderRadius(6)
            .border({ width: 1, color: alphaColor('#000000', 0.06) })
            .margin({ top: 10 })
          }
          .width('100%')
          .height('100%')
          .padding(6)
          .alignItems(HorizontalAlign.Center)
        }
        .width('100%')
        .height('100%')
        .backgroundColor(this.paletteColor(index))
        .borderRadius(AppTheme.SPACE_MD)
        .clip(true)
        .border({ width: 1, color: alphaColor('#FFFFFF', 0.16) })
      }
    }
    .width('100%')
    .height(140)
    .backgroundColor(bean.imageUri.length > 0 ? Color.Transparent : AppTheme.ACCENT_SOFT)
    .borderRadius(AppTheme.SPACE_MD)
    // 抠图是透明 PNG：矩形投影会沿包围盒形成一圈灰色“卡片边框”，因此只给默认豆袋和普通图片投影。
    .shadow({
      radius: BeanImageService.isCutout(bean.imageUri) ? 0 : 8,
      color: BeanImageService.isCutout(bean.imageUri) ? Color.Transparent : alphaColor('#000000', 0.10),
      offsetY: BeanImageService.isCutout(bean.imageUri) ? 0 : 3
    })
  }

  @Builder
  shelfItem(bean: Bean, index: number) {
    Column({ space: AppTheme.SPACE_XS }) {
      this.shelfBag(bean, index)

      Stack({ alignContent: Alignment.Bottom }) {
        Row()
          .width('100%')
          .height(5)
          .borderRadius(3)
          .backgroundColor(AppTheme.CARD_BG)
        Row()
          .width('100%')
          .height(2)
          .backgroundColor(alphaColor(AppTheme.ACCENT, 0.10))
          .borderRadius(1)
      }
      .width('100%')
      .height(6)
      .shadow({ radius: 5, color: alphaColor('#000000', 0.14), offsetY: 3 })

      Row({ space: AppTheme.SPACE_XS }) {
        Row()
          .width(6)
          .height(6)
          .borderRadius(3)
          .backgroundColor(this.paletteColor(index))
        Text(bean.name)
          .fontSize(AppTheme.FONT_BODY)
          .fontWeight(AppTheme.WEIGHT_MEDIUM)
          .fontColor(AppTheme.TEXT_PRIMARY)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')

      Row({ space: 2 }) {
        Text(this.stageLabel(bean))
          .fontSize(AppTheme.FONT_TINY)
          .fontColor(AppTheme.TEXT_TERTIARY)
        Text('·')
          .fontSize(AppTheme.FONT_TINY)
          .fontColor(AppTheme.TEXT_TERTIARY)
        Text(this.gramsText(BeanRules.remainOf(bean)))
          .fontSize(AppTheme.FONT_TINY)
          .fontColor(AppTheme.TEXT_TERTIARY)
        Text($r('app.string.beanGramUnit'))
          .fontSize(AppTheme.FONT_TINY)
          .fontColor(AppTheme.TEXT_TERTIARY)
        if (BeanRules.maturationFactorOf(bean.storageOpened, bean.storageRefrigerated) !== 1) {
          Text('·')
            .fontSize(AppTheme.FONT_TINY)
            .fontColor(AppTheme.TEXT_TERTIARY)
          Text($r('app.string.beanMaturationFactor',
            BeanRules.maturationFactorText(bean.storageOpened, bean.storageRefrigerated)))
            .fontSize(AppTheme.FONT_TINY)
            .fontWeight(AppTheme.WEIGHT_MEDIUM)
            .fontColor(AppTheme.ACCENT)
        }
      }
      .width('100%')
    }
    .width('100%')
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: AppTheme.PRESS_SCALE })
    .accessibilityText(bean.name)
    .gesture(LongPressGesture().onAction(() => {
      this.confirmDelete(bean);
    }))
    .onClick(() => {
      this.openBean(bean);
    })
  }

  @Builder
  shelfView() {
    Column() {
      Grid() {
        ForEach(this.beans, (bean: Bean, index: number) => {
          GridItem() {
            this.shelfItem(bean, index)
          }
        }, (bean: Bean, index: number) => this.versionIndex.cardKey(bean.id, this.dayKey, index))
      }
      .columnsTemplate('1fr 1fr 1fr')
      .columnsGap(AppTheme.SPACE_SM)
      .rowsGap(AppTheme.SPACE_MD)
      .width('100%')
      .height(Math.ceil(this.beans.length / 3) * 206 + (Math.ceil(this.beans.length / 3) - 1) * AppTheme.SPACE_MD)
    }
    .width('100%')
    .padding(AppTheme.SPACE_MD)
    .backgroundColor(alphaColor(AppTheme.ACCENT, 0.045))
    .borderRadius(AppTheme.CARD_RADIUS)
    .transition(TransitionEffect.OPACITY.animation({ duration: 200, curve: Curve.EaseOut }))
  }

  @Builder
  emptyCard() {
    Column({ space: AppTheme.SPACE_MD }) {
      Stack() {
        SymbolGlyph($r('sys.symbol.bag'))
          .fontSize(AppTheme.EMPTY_ART_ICON)
          .fontColor([AppTheme.ACCENT])
      }
      .width(AppTheme.CONNECT_ART_SIZE)
      .height(AppTheme.CONNECT_ART_SIZE)
      .borderRadius(AppTheme.CONNECT_ART_SIZE / 2)
      .backgroundColor(AppTheme.ACCENT_SOFT)

      Text($r('app.string.beanAddAction'))
        .fontSize(AppTheme.FONT_TITLE)
        .fontWeight(AppTheme.WEIGHT_MEDIUM)
        .fontColor(AppTheme.TEXT_PRIMARY)

      Text($r('app.string.beanEmptyHint'))
        .fontSize(AppTheme.FONT_CAPTION)
        .fontColor(AppTheme.TEXT_TERTIARY)
        .textAlign(TextAlign.Center)
    }
    .width('100%')
    .padding({ top: AppTheme.SPACE_XL, bottom: AppTheme.SPACE_XL })
    .border({
      width: 1,
      color: AppTheme.DIVIDER,
      style: BorderStyle.Dashed
    })
    .backgroundColor(AppTheme.CARD_BG)
    .borderRadius(AppTheme.CARD_RADIUS)
    .accessibilityText($r('app.string.beanAddAction'))
    .onClick(() => {
      this.addBean();
    })
  }

  @Builder
  pageContent() {
    Scroll(this.pageScroller) {
      Column({ space: AppTheme.SPACE_MD }) {
        this.header()

        if (this.allBeans.length === 0) {
          this.emptyCard()
        } else if (this.beans.length === 0) {
          Column({ space: AppTheme.SPACE_MD }) {
            Text($r('app.string.beanNoMatch'))
              .fontSize(AppTheme.FONT_BODY)
              .fontColor(AppTheme.TEXT_SECONDARY)
            Text($r('app.string.beanClearFilters'))
              .fontSize(AppTheme.FONT_BODY)
              .fontColor(AppTheme.ACCENT)
              .onClick(() => {
                this.clearFilters();
              })
          }
          .width('100%')
          .padding(AppTheme.SPACE_XL)
          .backgroundColor(AppTheme.CARD_BG)
          .borderRadius(AppTheme.CARD_RADIUS)
          .alignItems(HorizontalAlign.Center)
        } else {
          if (this.viewMode === VIEW_STACK) {
            this.stackView()
            if (this.stackProgress < 0.5) {
              Row({ space: AppTheme.SPACE_XS }) {
                SymbolGlyph($r('sys.symbol.chevron_up'))
                  .fontSize(AppTheme.FONT_TINY)
                  .fontColor([AppTheme.TEXT_TERTIARY])
                Text($r('app.string.beanStackExpandHint'))
                  .fontSize(AppTheme.FONT_TINY)
                  .fontColor(AppTheme.TEXT_TERTIARY)
              }
              .width('100%')
              .height(AppTheme.MIN_TOUCH)
              .justifyContent(FlexAlign.Center)
              .visibility(this.stackAnimating ? Visibility.Hidden : Visibility.Visible)
              .transition(TransitionEffect.OPACITY.animation({ duration: 160, curve: Curve.EaseOut }))
              .onClick(() => {
                this.toggleStack();
              })
            } else {
              Row({ space: AppTheme.SPACE_XS }) {
                SymbolGlyph($r('sys.symbol.chevron_down'))
                  .fontSize(AppTheme.FONT_TINY)
                  .fontColor([AppTheme.TEXT_TERTIARY])
                Text($r('app.string.beanStackCollapseHint'))
                  .fontSize(AppTheme.FONT_TINY)
                  .fontColor(AppTheme.TEXT_TERTIARY)
              }
              .width('100%')
              .height(AppTheme.MIN_TOUCH)
              .justifyContent(FlexAlign.Center)
              .visibility(this.stackAnimating ? Visibility.Hidden : Visibility.Visible)
              .transition(TransitionEffect.OPACITY.animation({ duration: 160, curve: Curve.EaseOut }))
              .onClick(() => {
                this.toggleStack();
              })
            }
          } else {
            this.shelfView()
          }

          Text($r('app.string.beanListLongPressHint'))
            .fontSize(AppTheme.FONT_TINY)
            .fontColor(AppTheme.TEXT_TERTIARY)
            .width('100%')
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({
        left: AppTheme.PAGE_PADDING,
        right: AppTheme.PAGE_PADDING,
        top: this.topInset(),
        bottom: AppTheme.CONTENT_BOTTOM_INSET_TABS
          + (this.viewMode === VIEW_STACK ? STACK_EXPAND_DISTANCE : 0)
      })
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .align(Alignment.TopStart)
    .backgroundColor(AppTheme.BG)
    .onVisibleAreaChange([0.0, 1.0], (isVisible: boolean, currentRatio: number) => {
      if (isVisible && currentRatio > 0.9) {
        this.syncBeans();
      }
    })
    .onDidScroll(() => {
      this.onStackScroll();
    })
    .onScrollStop(() => {
      this.onPageScrollStop();
    })
  }

  build() {
    Stack() {
      this.pageContent()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppTheme.BG)
  }
}
