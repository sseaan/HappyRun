import { AppTheme } from '../common/AppTheme';

/**
 * 设备卡片（M1）：自制占位图 + 名称 + 连接状态 + 电量 + 连接/断开动作。
 *
 * 状态双编码：圆点颜色 + “已连接 / 未连接”文字（docs/design.md 6.6）。
 * 整卡可点，动作区不单独接收点击，避免弹窗重复触发。
 */
@Component
export struct DeviceCard {
  @Prop deviceName: string = '';
  @Prop battery: number = 0;
  @Prop charging: boolean = false;
  @Prop connected: boolean = false;
  @Prop busy: boolean = false;
  @Prop busyLabel: Resource = $r('app.string.connecting');
  onConnect: () => void = () => {};
  onDisconnect: () => void = () => {};
  /** 已连接时点卡片本体：进入控制页（断开走右侧动作区）。 */
  onOpen: () => void = () => {};
  onLongPress: () => void = () => {};

  private statusColor(): ResourceColor {
    return this.connected ? AppTheme.SUCCESS : AppTheme.TEXT_TERTIARY;
  }

  @Builder
  batteryLine() {
    if (this.battery >= 0) {
      Row({ space: AppTheme.SPACE_XS }) {
        SymbolGlyph(this.charging ? $r('sys.symbol.battery_bolt_fill') : $r('sys.symbol.battery'))
          .fontSize(AppTheme.ICON_SM)
          .fontColor([AppTheme.TEXT_SECONDARY])
        Row() {
          Text(this.battery.toString())
            .fontSize(AppTheme.FONT_CAPTION)
            .fontColor(AppTheme.TEXT_SECONDARY)
          Text($r('app.string.percentUnit'))
            .fontSize(AppTheme.FONT_CAPTION)
            .fontColor(AppTheme.TEXT_SECONDARY)
        }
        if (this.charging) {
          Text($r('app.string.batteryCharging'))
            .fontSize(AppTheme.FONT_CAPTION)
            .fontColor(AppTheme.TEXT_TERTIARY)
        }
      }
    }
  }

  @Builder
  actionArea() {
    if (this.busy) {
      Row({ space: AppTheme.SPACE_XS }) {
        LoadingProgress()
          .width(AppTheme.ICON_SM)
          .height(AppTheme.ICON_SM)
          .color(AppTheme.ACCENT)
        Text(this.busyLabel)
          .fontSize(AppTheme.FONT_CAPTION)
          .fontColor(AppTheme.TEXT_SECONDARY)
      }
      .height(AppTheme.MIN_TOUCH)
      .padding({ left: AppTheme.SPACE_SM, right: AppTheme.SPACE_SM })
    } else if (this.connected) {
      Row() {
        Text($r('app.string.disconnectDevice'))
          .fontSize(AppTheme.FONT_BODY)
          .fontColor(AppTheme.TEXT_SECONDARY)
          .height(AppTheme.MIN_TOUCH)
          .padding({ left: AppTheme.SPACE_SM, right: AppTheme.SPACE_SM })
      }
      .onClick(() => {
        if (!this.busy) {
          this.onDisconnect();
        }
      })
    } else {
      Text($r('app.string.connectButton'))
        .fontSize(AppTheme.FONT_BODY)
        .fontWeight(AppTheme.WEIGHT_MEDIUM)
        .fontColor(AppTheme.ACCENT)
        .height(AppTheme.MIN_TOUCH)
        .padding({ left: AppTheme.SPACE_MD, right: AppTheme.SPACE_MD })
        .borderRadius(AppTheme.MIN_TOUCH / 2)
        .backgroundColor(AppTheme.ACCENT_SOFT)
    }
  }

  build() {
    Row({ space: AppTheme.SPACE_MD }) {
      Stack() {
        SymbolGlyph($r('sys.symbol.cup_fill'))
          .fontSize(AppTheme.DEVICE_THUMB_ICON)
          .fontColor([AppTheme.ACCENT])
      }
      .width(AppTheme.DEVICE_THUMB_SIZE)
      .height(AppTheme.DEVICE_THUMB_SIZE)
      .borderRadius(AppTheme.ROW_RADIUS)
      .backgroundColor(AppTheme.ACCENT_SOFT)
      .accessibilityText($r('app.string.deviceImageLabel'))

      Column({ space: AppTheme.SPACE_XS }) {
        Row({ space: AppTheme.SPACE_SM }) {
          Text(this.deviceName)
            .fontSize(AppTheme.FONT_TITLE)
            .fontWeight(AppTheme.WEIGHT_MEDIUM)
            .fontColor(AppTheme.TEXT_PRIMARY)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .flexShrink(1)
        }
        .width('100%')

        Row({ space: AppTheme.SPACE_SM }) {
          Row({ space: 6 }) {
            Stack()
              .width(AppTheme.STATUS_DOT_SIZE)
              .height(AppTheme.STATUS_DOT_SIZE)
              .borderRadius(AppTheme.STATUS_DOT_SIZE / 2)
              .backgroundColor(this.statusColor())
            Text(this.connected ? $r('app.string.connected') : $r('app.string.unconnected'))
              .fontSize(AppTheme.FONT_CAPTION)
              .fontColor(this.statusColor())
          }

          this.batteryLine()
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      this.actionArea()
    }
    .width('100%')
    .padding(AppTheme.CARD_PADDING)
    .backgroundColor(AppTheme.CARD_BG)
    .borderRadius(AppTheme.CARD_RADIUS)
    .enabled(!this.busy)
    .accessibilityGroup(true)
    .accessibilityText($r('app.string.deviceCardActionHint'))
    .gesture(LongPressGesture().onAction(() => {
      if (!this.busy) {
        this.onLongPress();
      }
    }))
    .onClick(() => {
      if (this.busy) {
        return;
      }
      if (this.connected) {
        // 已连接：点卡片回到控制页；断开走右侧“断开”。
        this.onOpen();
      } else {
        this.onConnect();
      }
    })
  }
}
