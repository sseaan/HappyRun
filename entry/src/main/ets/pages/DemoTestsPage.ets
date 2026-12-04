import { HdsNavDestination, HdsNavDestinationTitleMode } from '@kit.UIDesignKit';
import { AppTheme } from '../common/AppTheme';
import { immersiveTitleBar } from '../common/HdsTitleBar';
import { DemoInjection, DemoScenario } from '../services/demo-injection';
import { ControlVM } from '../viewmodels/ControlVM';

class DemoScenarioItem {
  readonly scenario: number;
  readonly label: Resource;
  readonly description: Resource;

  constructor(scenario: number, label: Resource, description: Resource) {
    this.scenario = scenario;
    this.label = label;
    this.description = description;
  }
}

function scenarioItems(): DemoScenarioItem[] {
  return [
    new DemoScenarioItem(DemoScenario.NO_DEVICE,
      $r('app.string.demoScenarioNoDevice'), $r('app.string.demoScenarioNoDeviceDesc')),
    new DemoScenarioItem(DemoScenario.CONNECT_FAIL,
      $r('app.string.demoScenarioConnectFail'), $r('app.string.demoScenarioConnectFailDesc')),
    new DemoScenarioItem(DemoScenario.BLUETOOTH_OFF,
      $r('app.string.demoScenarioBluetoothOff'), $r('app.string.demoScenarioBluetoothOffDesc')),
    new DemoScenarioItem(DemoScenario.UNEXPECTED_DISCONNECT,
      $r('app.string.demoScenarioDisconnect'), $r('app.string.demoScenarioDisconnectDesc')),
    new DemoScenarioItem(DemoScenario.SAVE_FAIL,
      $r('app.string.demoScenarioSaveFail'), $r('app.string.demoScenarioSaveFailDesc'))
  ];
}

/**
 * 演示测试（M6，规格 4.5）。
 *
 * - 五个 Mock 场景，同一时刻只激活一个；
 * - 每行右侧“恢复正常”清除注入；
 * - “意外断连”激活时立即冻结当前运行（标记未连接）；
 * - 页面底部保留材质走查开关，便于 M7 两态回归。
 */
@Component
export struct DemoTestsPage {
  @StorageLink('demoScenario') demoScenario: number = DemoScenario.NONE;
  @StorageLink('materialEnabled') materialEnabled: boolean = true;

  private activate(scenario: number): void {
    DemoInjection.set(scenario);
    if (scenario === DemoScenario.UNEXPECTED_DISCONNECT) {
      ControlVM.handleUnexpectedDisconnect();
    }
  }

  @Builder
  scenarioRow(item: DemoScenarioItem) {
    Row({ space: AppTheme.SPACE_SM }) {
      Column({ space: 2 }) {
        Text(item.label)
          .fontSize(AppTheme.FONT_BODY)
          .fontWeight(this.demoScenario === item.scenario ? AppTheme.WEIGHT_MEDIUM : AppTheme.WEIGHT_REGULAR)
          .fontColor(this.demoScenario === item.scenario ? AppTheme.ACCENT : AppTheme.TEXT_PRIMARY)
        Text(item.description)
          .fontSize(AppTheme.FONT_TINY)
          .fontColor(AppTheme.TEXT_TERTIARY)
          .maxLines(2)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (this.demoScenario === item.scenario) {
        Text($r('app.string.demoRestoreNormal'))
          .fontSize(AppTheme.FONT_CAPTION)
          .fontColor(AppTheme.ACCENT)
          .padding({
            left: AppTheme.SPACE_MD,
            right: AppTheme.SPACE_MD,
            top: AppTheme.SPACE_SM,
            bottom: AppTheme.SPACE_SM
          })
          .borderRadius(AppTheme.ROW_RADIUS)
          .backgroundColor(AppTheme.ACCENT_SOFT)
          .onClick(() => {
            DemoInjection.clear();
          })
      } else {
        Text($r('app.string.demoInactive'))
          .fontSize(AppTheme.FONT_TINY)
          .fontColor(AppTheme.TEXT_TERTIARY)
      }
    }
    .width('100%')
    .padding({ top: AppTheme.SPACE_MD, bottom: AppTheme.SPACE_MD })
    .onClick(() => {
      if (this.demoScenario !== item.scenario) {
        this.activate(item.scenario);
      }
    })
  }

  build() {
    HdsNavDestination() {
      Scroll() {
        Column({ space: AppTheme.SPACE_MD }) {
          Text($r('app.string.demoTestsNotice'))
            .fontSize(AppTheme.FONT_CAPTION)
            .fontColor(AppTheme.TEXT_SECONDARY)
            .width('100%')

          Column() {
            ForEach(scenarioItems(), (item: DemoScenarioItem) => {
              Column() {
                this.scenarioRow(item)
                if (item.scenario !== DemoScenario.SAVE_FAIL) {
                  Divider().color(AppTheme.DIVIDER)
                }
              }
              .width('100%')
            }, (item: DemoScenarioItem) => item.scenario.toString())
          }
          .width('100%')
          .padding({ left: AppTheme.CARD_PADDING, right: AppTheme.CARD_PADDING })
          .backgroundColor(AppTheme.CARD_BG)
          .borderRadius(AppTheme.CARD_RADIUS)

          Text($r('app.string.demoScenarioHint'))
            .fontSize(AppTheme.FONT_TINY)
            .fontColor(AppTheme.TEXT_TERTIARY)
            .width('100%')

          Column({ space: AppTheme.SPACE_SM }) {
            Text($r('app.string.materialWalkthroughTitle'))
              .fontSize(AppTheme.FONT_TITLE)
              .fontWeight(AppTheme.WEIGHT_MEDIUM)
              .fontColor(AppTheme.TEXT_PRIMARY)
              .width('100%')
            Row({ space: AppTheme.SPACE_SM }) {
              Text($r('app.string.materialWalkthroughDesc'))
                .fontSize(AppTheme.FONT_CAPTION)
                .fontColor(AppTheme.TEXT_TERTIARY)
                .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.materialEnabled })
                .selectedColor(AppTheme.ACCENT)
                .onChange((value: boolean) => {
                  this.materialEnabled = value;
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
    .titleBar(immersiveTitleBar($r('app.string.demoTestsTitle')))
    .titleMode(HdsNavDestinationTitleMode.MINI)
    .backgroundColor(AppTheme.BG)
  }
}
