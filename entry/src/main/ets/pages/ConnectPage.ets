import { HdsNavDestination } from '@kit.UIDesignKit';
import { ConnectFailure, ConnectStage } from '../domain/device-state';
import { AppNav, AppRoutes } from '../common/AppRoutes';
import { AppTheme, alphaColor } from '../common/AppTheme';
import { connectFailureText } from '../common/ConnectFailureText';
import { ConnectVM } from '../viewmodels/ConnectVM';

/**
 * 连接 / 初始化过渡页（M2，规格 4.2）。
 *
 * - 两段式进度：连接中 → 初始化中（真实耗时由蓝牙与协议握手决定）；
 * - 连接中不提供操作，系统返回也被吞掉，避免误触打断；
 * - 失败态：原因文案 + “重试” + “返回设备列表 / 返回控制页”；
 * - 成功后清栈进入控制首页（列表不再回退）。
 */
@Component
export struct ConnectPage {
  /** true 表示从控制首页发起重连，仅影响失败态的返回文案。 */
  @Prop fromControl: boolean = false;
  @StorageProp('connectStage') stage: number = ConnectStage.IDLE;
  @StorageProp('connectFailure') failure: number = ConnectFailure.NONE;
  @StorageProp('deviceListDeviceName') deviceName: string = '';
  @StorageProp('safeAreaTopPx') safeAreaTopPx: number = 0;

  aboutToAppear(): void {
    this.run();
  }

  private async run(): Promise<void> {
    const ok: boolean = await ConnectVM.start();
    if (ok) {
      if (this.fromControl) {
        // 重连：退掉过渡页，回到已在栈里的控制页。
        AppNav.back();
      } else {
        // 首连成功：清栈并进入控制页，返回键直接回到设备列表（规格 4.1 / 6.2）。
        AppNav.resetTo(AppRoutes.CONTROL);
      }
    }
  }

  private isBusy(): boolean {
    return this.stage === ConnectStage.CONNECTING || this.stage === ConnectStage.INITIALIZING;
  }

  private isFailed(): boolean {
    return this.failure !== ConnectFailure.NONE;
  }

  private stageText(): Resource {
    return this.stage === ConnectStage.INITIALIZING
      ? $r('app.string.initializing')
      : $r('app.string.connecting');
  }

  private stageHint(): Resource {
    return this.stage === ConnectStage.INITIALIZING
      ? $r('app.string.initializingHint')
      : $r('app.string.connectingHint');
  }

  private segmentColor(index: number): ResourceColor {
    if (this.isFailed()) {
      return AppTheme.ACCENT_TRACK;
    }
    if (this.stage === ConnectStage.INITIALIZING) {
      return index === 0 ? alphaColor(AppTheme.ACCENT, 0.55) : AppTheme.ACCENT;
    }
    return index === 0 ? AppTheme.ACCENT : AppTheme.ACCENT_TRACK;
  }

  private backLabel(): Resource {
    return this.fromControl
      ? $r('app.string.backToControlTitle')
      : $r('app.string.backToDeviceList');
  }

  private onRetry(): void {
    this.run();
  }

  @Builder
  progressBlock() {
    LoadingProgress()
      .width(AppTheme.LOADING_INDICATOR)
      .height(AppTheme.LOADING_INDICATOR)
      .color(AppTheme.ACCENT)

    Text(this.stageText())
      .fontSize(AppTheme.FONT_TITLE)
      .fontWeight(AppTheme.WEIGHT_MEDIUM)
      .fontColor(AppTheme.TEXT_PRIMARY)

    Row({ space: AppTheme.SPACE_SM }) {
      Stack()
        .width(AppTheme.STAGE_SEGMENT_WIDTH)
        .height(AppTheme.STAGE_SEGMENT_HEIGHT)
        .borderRadius(AppTheme.STAGE_SEGMENT_HEIGHT / 2)
        .backgroundColor(this.segmentColor(0))
        .animation({ duration: 200, curve: Curve.EaseOut })
      Stack()
        .width(AppTheme.STAGE_SEGMENT_WIDTH)
        .height(AppTheme.STAGE_SEGMENT_HEIGHT)
        .borderRadius(AppTheme.STAGE_SEGMENT_HEIGHT / 2)
        .backgroundColor(this.segmentColor(1))
        .animation({ duration: 200, curve: Curve.EaseOut })
    }

    Text(this.stageHint())
      .fontSize(AppTheme.FONT_CAPTION)
      .fontColor(AppTheme.TEXT_TERTIARY)
      .textAlign(TextAlign.Center)
      .maxLines(2)
  }

  @Builder
  failureBlock() {
    Stack() {
      SymbolGlyph($r('sys.symbol.exclamationmark_triangle'))
        .fontSize(AppTheme.EMPTY_ART_ICON)
        .fontColor([AppTheme.ERROR])
    }
    .width(AppTheme.EMPTY_ART_SIZE)
    .height(AppTheme.EMPTY_ART_SIZE)
    .borderRadius(AppTheme.EMPTY_ART_SIZE / 2)
    .backgroundColor(alphaColor(AppTheme.ERROR, 0.12))

    Text($r('app.string.connectFailedTitle'))
      .fontSize(AppTheme.FONT_HEADING)
      .fontWeight(AppTheme.WEIGHT_MEDIUM)
      .fontColor(AppTheme.TEXT_PRIMARY)

    Text(connectFailureText(this.failure))
      .fontSize(AppTheme.FONT_BODY)
      .fontColor(AppTheme.TEXT_SECONDARY)
      .textAlign(TextAlign.Center)
      .maxLines(3)

    Column({ space: AppTheme.SPACE_MD }) {
      Button($r('app.string.retryTitle'))
        .height(AppTheme.RECOMMENDED_TOUCH)
        .fontSize(AppTheme.FONT_TITLE)
        .fontWeight(AppTheme.WEIGHT_MEDIUM)
        .fontColor(AppTheme.ON_ACCENT)
        .backgroundColor(AppTheme.ACCENT)
        .borderRadius(AppTheme.RECOMMENDED_TOUCH / 2)
        .constraintSize({ minWidth: AppTheme.BOTTOM_BAR_MIN_WIDTH })
        .onClick(() => {
          this.onRetry();
        })

      Button(this.backLabel())
        .height(AppTheme.RECOMMENDED_TOUCH)
        .fontSize(AppTheme.FONT_TITLE)
        .fontColor(AppTheme.TEXT_PRIMARY)
        .backgroundColor(AppTheme.CARD_BG)
        .borderRadius(AppTheme.RECOMMENDED_TOUCH / 2)
        .constraintSize({ minWidth: AppTheme.BOTTOM_BAR_MIN_WIDTH })
        .onClick(() => {
          AppNav.back();
        })
    }
    .margin({ top: AppTheme.SPACE_MD })
  }

  build() {
    HdsNavDestination() {
      Column() {
        Column({ space: AppTheme.SPACE_MD }) {
          Stack() {
            SymbolGlyph($r('sys.symbol.cup_fill'))
              .fontSize(AppTheme.DEVICE_THUMB_ICON)
              .fontColor([AppTheme.ACCENT])
          }
          .width(AppTheme.CONNECT_ART_SIZE)
          .height(AppTheme.CONNECT_ART_SIZE)
          .borderRadius(AppTheme.CONNECT_ART_SIZE / 2)
          .backgroundColor(AppTheme.ACCENT_SOFT)

          Text(this.deviceName)
            .fontSize(AppTheme.FONT_HEADING)
            .fontWeight(AppTheme.WEIGHT_MEDIUM)
            .fontColor(AppTheme.TEXT_PRIMARY)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          if (this.isFailed()) {
            this.failureBlock()
          } else {
            this.progressBlock()
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
        .padding({ left: AppTheme.PAGE_PADDING, right: AppTheme.PAGE_PADDING })
      }
      .width('100%')
      .height('100%')
      .padding({
        top: this.safeAreaTopPx > 0
          ? this.getUIContext().px2vp(this.safeAreaTopPx) + AppTheme.SPACE_XL
          : AppTheme.SPACE_XL,
        bottom: AppTheme.SPACE_XL
      })
      .justifyContent(FlexAlign.Center)
      .backgroundColor(AppTheme.BG)
    }
    .hideTitleBar(true)
    .systemTransition(NavigationSystemTransitionType.SLIDE_RIGHT)
    .backgroundColor(AppTheme.BG)
    .onBackPressed(() => {
      // 连接中不响应返回：避免中途离开导致状态与页面不一致。
      return this.isBusy();
    })
  }
}
