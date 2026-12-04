# HappyRun 设计规范（初稿）

> 状态：**设计基线草案**，随实现迭代。
> 视觉语言参考同作者的 `GDUT-Helper/docs/DESIGN.md`（其又参考 `FengHDSL/XJAU-Helper`，MIT）。只借鉴**视觉语法与原生材质用法**，不复用其业务代码与文案。
> 行为规格见 `docs/prototype.md`；开发计划见 `PLAN.md`；决策记录见 `docs/decisions.md`。
> 本文是**视觉唯一来源**：颜色、字号、间距、组件外观以本文为准。

---

## 1. 设计目标

1. **原生 HarmonyOS 质感**：沉浸光感、悬浮操作栏、按压缩放，不做"仿 iOS / 仿 Material"。
2. **单层视觉**：一张卡片只保留一层底，不出现"卡套卡""胶囊套胶囊"。
3. **状态优先**：用户进入控制页后 3 秒内能判断"连没连、在做什么、下一步能点什么"。
4. **光感可降级**：设备不支持或系统关闭材质时，界面依然完整可读、按钮可见。
5. **模拟可辨**：演示数值与演示场景有明确文字标识，不伪装真实读数。
6. **可访问**：浅色/深色、字体放大、对比度不足场景下仍可用。

---

## 2. 设计令牌

### 2.1 间距与尺寸（4vp 网格）

| 令牌 | 值 | 用途 |
|---|---|---|
| `SPACE_XS` | 4 | 图标与文字 |
| `SPACE_SM` | 8 | 卡内元素间隙 |
| `SPACE_MD` | 12 | 卡片之间 |
| `SPACE_LG` | 16 | 页面左右边距、卡内边距 |
| `SPACE_XL` | 24 | 区块之间 |
| `PAGE_PADDING` | 16 | 页面水平留白 |
| `CARD_RADIUS` | 20 | 卡片 |
| `CARD_PADDING` | 16 | 卡片内边距 |
| `ROW_RADIUS` | 16 | 行、输入条 |
| `TITLE_BAR_HEIGHT` | 56 | 标题栏 |
| `BOTTOM_BAR_HEIGHT` | 56 | 悬浮操作栏 |
| `BOTTOM_BAR_MARGIN` | 20 | 操作栏距屏底 |
| `BOTTOM_BAR_SIDE` | 16 | 操作栏左右留白 |
| `CONTENT_BOTTOM_INSET` | 104 | 可滚动内容底部避让 |
| `MIN_TOUCH` | 40 | 最小点击区域（推荐 48） |
| `DEVICE_THUMB_SIZE` | 56 | 设备卡片占位图边长 |
| `STATUS_DOT_SIZE` | 8 | 连接状态圆点直径 |
| `EMPTY_ART_SIZE` | 96 | 空态插画直径 |
| `LOADING_INDICATOR` | 36 | 区块级 Loading 直径 |
| `CONNECT_ART_SIZE` | 72 | 连接过渡页设备图直径 |
| `STAGE_SEGMENT_WIDTH` | 56 | 两段式进度单段宽度 |
| `STAGE_SEGMENT_HEIGHT` | 4 | 两段式进度条高度 |
| `TEMP_RING_MAX_SIZE` | 240 | 温度圆环最大直径（无卡片版） |
| `TEMP_RING_STROKE` | 10 | 温度圆环轨道宽度 |
| `MODE_BUTTON_HEIGHT` | 72 | 模式按钮高度 |
| `MODE_BUTTON_RADIUS` | 16 | 模式按钮圆角 |
| `MODE_ICON_SIZE` | 24 | 模式按钮图标 |
| `WATERMARK_SIZE` | 120 | 状态卡设备轮廓水印 |
| `INFO_CARD_HEIGHT` | 120 | 倒计时/参数摘要卡高度 |
| `SETTING_ROW_HEIGHT` | 56 | 设置页参数行高度 |
| `PICKER_HEIGHT` | 200 | 滚轮弹出层高度 |
| `COMPACT_WHEEL_HEIGHT` | 176 | 个性设置温度滚轮高度（比原 200 略收） |
| `TIME_WHEEL_HEIGHT` | 144 | 个性设置时间滚轮高度（比原 176 略收） |
| `SCRIM` | `rgba(0,0,0,0.18)` | 保存/恢复遮罩 |
| `GAUGE_TRACK` | `$r('sys.color.ohos_id_color_button_normal')` | 温度圆环/电量轨道（中性） |
| `GAUGE_TRACK_CANVAS` | `rgba(120,120,128,0.24)` | Canvas 侧的中性轨道颜色 |
| `GAUGE_DOT_SIZE` | 10 | 预设温度标记点直径 |
| `BATTERY_RING_SIZE` | 44 | 电量圆环直径 |
| `POWER_BUTTON_SIZE` | 56 | 控制页紧急停止按钮直径 |
| `UNIT_BUTTON_SIZE` | 44 | 单位切换按钮直径 |
| `CONTROL_TILE_HEIGHT` | 72 | 控制页磁贴高度 |
| `STAT_BAR_MAX_HEIGHT` | 96 | 杯数统计柱状图最大高度 |
| `STAT_BAR_WIDTH` | 18 | 杯数统计柱宽 |

### 2.2 字号

| 令牌 | 值 | 用途 |
|---|---|---|
| `FONT_TINY` | 10 | 底栏/角标文字 |
| `FONT_CAPTION` | 12 | 次要说明、单位 |
| `FONT_BODY` | 14 | 正文 |
| `FONT_TITLE` | 16 | 卡片标题、按钮 |
| `FONT_HEADING` | 20 | 页面标题 |
| `FONT_DISPLAY` | 28 | 关键数值（电量、参数摘要） |
| `FONT_HERO` | 44 | 温度圆环中心数值 |

字重：标题 500–600，正文 400，关键数值 600。

### 2.3 颜色

**优先使用系统语义色**，保证深色模式与系统主题自动适配：

| 令牌 | 取值 | 用途 |
|---|---|---|
| `TEXT_PRIMARY` | `$r('sys.color.font_primary')` | 主文字 |
| `TEXT_SECONDARY` | `$r('sys.color.font_secondary')` | 次文字、未选中态 |
| `TEXT_TERTIARY` | `$r('sys.color.font_tertiary')` | 辅助说明 |
| `BG` | `$r('sys.color.ohos_id_color_sub_background')` | 页面底 |
| `CARD_BG` | `$r('sys.color.ohos_id_color_card_bg')` | 卡片兜底色 |
| `DIVIDER` | `$r('sys.color.ohos_id_color_list_separator')` | 分隔线 |
| `ACCENT` | `#C4703C`（琥珀棕，可在主题层替换） | 强调色 |
| `ACCENT_SOFT` | `ACCENT @ 12%` | 选中底、图标底色 |
| `ON_ACCENT` | 浅强调色用深色前景，深强调色用白色 | 实底上的文字 |
| `SUCCESS` | `$r('sys.color.confirm')` 备选 `#2E7D5B` | 已连接、完成态（系统语义绿，暗色自动适配） |
| `TEMP_LOW` / `TEMP_MID` / `TEMP_HIGH` | `#2E7D5B` / `#B7791F` / `#B3261E` | 温度圆环分段色：<60℃ / 60–85℃ / ≥85℃（按 ℃ 判断，仅视觉） |
| `WARNING` | `#B7791F` | 低电量、提醒 |
| `ERROR` | `#B3261E`（若系统提供语义 warning 色则优先） | 断连、失败 |
| `ERROR_SOFT` | `ERROR @ 12%` | 设备故障提示条底色 |

规则：

- 强调色只用于**当前选中态、主操作、关键数值**，一屏不超过 3 处。
- 颜色不作为唯一状态标识，必须同时有文字（如"未连接"）。
- 半透明底一律由 `ACCENT` 用 alpha 派生，不写死第二套颜色。

---

## 3. 沉浸光感

### 3.1 启用条件

`module.json5` 声明：

```json5
"metadata": [
  { "name": "ohos.arkui.UIMaterial.state", "value": "enable" }
]
```

窗口开启全屏布局，让材质与内容自然叠压：

```ts
const mainWindow = windowStage.getMainWindowSync();
mainWindow.setWindowLayoutFullScreen(true);
```

### 3.2 能力检测与降级（统一入口）

所有材质调用集中到一个工具类，避免各页面各写一套判断：

```ts
import { hdsMaterial } from '@kit.UIDesignKit';

export class MaterialPolicy {
  static supported(): boolean {
    try {
      const types: hdsMaterial.MaterialType[] = hdsMaterial.getSystemMaterialTypes();
      for (let i = 0; i < types.length; i++) {
        if (types[i] === hdsMaterial.MaterialType.IMMERSIVE) return true;
      }
      return false;
    } catch (e) {
      return false;
    }
  }

  static type(): hdsMaterial.MaterialType {
    return MaterialPolicy.supported()
      ? hdsMaterial.MaterialType.IMMERSIVE
      : hdsMaterial.MaterialType.ADAPTIVE;
  }

  static level(): hdsMaterial.MaterialLevel {
    return MaterialPolicy.supported()
      ? hdsMaterial.MaterialLevel.ADAPTIVE
      : hdsMaterial.MaterialLevel.SMOOTH;
  }
}
```

降级规则：

| 场景 | 支持 IMMERSIVE | 不支持 |
|---|---|---|
| 标题栏 / 操作栏 | `IMMERSIVE + ADAPTIVE` | `ADAPTIVE`，无材质则用半透明卡片底 |
| 自定义按钮（Toggle 承载） | `uiMaterial.ImmersiveMaterial` | 半透明卡片底 + 0.5vp 淡亮边 + 轻阴影 |
| 卡片 | 材质承载层 | `CARD_BG` |

硬性要求：**材质消失后控件必须仍然可见、可点、可读**。

### 3.3 反例（禁止）

- 外层胶囊里再套一层胶囊。
- 材质层上再叠不透明 `backgroundColor` 或 `backgroundBlurStyle`。
- 普通 `Button` 直接挂系统材质（真机可能不渲染）。
- 用模糊模拟材质后又盖实色，导致"有材质但看不见内容"。

### 3.4 自定义材质承载（按钮类）

参考 GDUT-Helper 的 FAB 实现，用透明 `Toggle` 作材质层，内容作为兄弟节点：

```ts
Stack() {
  Toggle({ type: ToggleType.Button, isOn: false })
    .width(56).height(56).borderRadius(28)
    .backgroundColor(Color.Transparent)
    .selectedColor(Color.Transparent)
    .systemMaterial(this.material())
    .hitTestBehavior(HitTestMode.None)

  SymbolGlyph($r('sys.symbol.pause'))
    .fontSize(24)
    .fontColor([this.onAccent])
    .hitTestBehavior(HitTestMode.None)
}
```

```ts
private material(): uiMaterial.Material | undefined {
  try {
    if (!uiMaterial.isImmersiveMaterialSupported()) return undefined;
    return new uiMaterial.ImmersiveMaterial({
      style: uiMaterial.ImmersiveStyle.REGULAR,
      applyShadow: true,
      interactive: true,
      lightEffect: { color: ThemeColor.alpha(this.accent, 0.28) }
    });
  } catch (e) {
    return undefined;
  }
}
```

要点：承载层与内容都**不能有不透明底色**；`hitTestBehavior(None)` 保证点击落到承载层。

---

## 4. 悬浮操作栏（Floating Action Bar）

HappyRun 是单流程应用，没有多 Tab，因此"悬浮底栏"落地为**每页唯一的悬浮主操作栏**：

```
┌──────────────────────────────────────┐
│                                      │
│              页面内容                 │
│                                      │
│      ╭────────────────────────╮      │  ← 距底 20vp，左右 16vp
│      │   搜索设备 / 紧急停止    │      │     高 56vp，圆角 28vp
│      ╰────────────────────────╯      │
└──────────────────────────────────────┘
```

规格：

| 项 | 值 |
|---|---|
| 高度 | 56vp，圆角 28vp（胶囊） |
| 位置 | 距屏底 `BOTTOM_BAR_MARGIN = 20`，左右 `16` |
| 宽度 | 内容自适应，最小 200vp，最大 屏宽 − 32 |
| 承载 | 透明 `Toggle`（Button 型）+ `ImmersiveMaterial`，`lightEffect` 用强调色 28% |
| 内容 | 图标 20vp + 文字 `FONT_TITLE`，间距 8vp；内容层 `hitTestBehavior(None)` |
| 主操作 | 强调色实底 + `ON_ACCENT` 文字（不需要材质） |
| 次操作 | 材质底 + `TEXT_PRIMARY` 文字 |
| 危险操作 | 透明/材质底 + `ERROR` 文字与图标（如"紧急停止"） |
| 降级 | 材质不可用时：`ACCENT_SOFT`/`CARD_BG` 底 + 0.5vp 淡亮边 + 阴影 |
| 按压 | 缩放 0.96，100ms；不改变布局 |

页面映射（与行为规格一致）：

| 页面 | 主操作 | 次操作 |
|---|---|---|
| 设备列表 | 搜索设备（空闲）/ 搜索中（禁用+进度） | 无 |
| 连接过渡页 | 无（不提供操作，避免误触） | 失败时出现"重试"+"返回列表" |
| 控制首页（待机） | 无（模式按钮即启动） | — |
| 控制首页（运行中） | 紧急停止（危险态悬浮栏） | — |
| 控制首页（未连接/异常） | 重新连接 | — |
| 设置页 | 保存 | 恢复默认设置（标题栏右侧） |

约束：**同一页面最多一个悬浮主操作**；不允许出现两个同款悬浮按钮。

---

## 5. 悬浮标题栏

用 HDS 原生标题栏，滚动内容从下方穿过时渐变模糊：

```ts
// import { HdsNavigation, HdsNavigationTitleMode } from '@kit.UIDesignKit';
// import { BlurStrategy, ScrollEffectType } from '@kit.UIDesignKit';
HdsNavigation(this.stack) { /* 页面内容 */ }
  .titleBar({
    avoidLayoutSafeArea: true,
    enableComponentSafeArea: false,
    content: { title: { mainTitle: '控制' }, menu: { value: [], maxCount: 1 } },
    style: {
      blurStrategy: BlurStrategy.ENABLE,
      systemMaterialEffect: {
        materialType: MaterialPolicy.type(),
        materialLevel: MaterialPolicy.level()
      },
      scrollEffectOpts: {
        enableScrollEffect: true,
        scrollEffectType: ScrollEffectType.GRADIENT_BLUR
      }
    }
  })
  .titleMode(HdsNavigationTitleMode.MINI)
  .hideBackButton(true)
```

规则：

- 标题简洁：设备列表页不显示标题（用大标题区），控制页显示设备名，设置页显示"个性设置"。
- 右侧最多 2 个图标动作（如"更多设置"）；图标 20vp。
- 材质常驻，不因页面滚动而消失。

---

## 6. 组件规范

### 6.1 卡片（状态卡 / 信息卡）

- 圆角 `CARD_RADIUS = 20`，内边距 16，卡片间距 12。
- 一层底：材质可用时用材质承载层；否则 `CARD_BG`。
- 不使用描边+阴影+底色三层叠加。
- 卡内标题 `FONT_TITLE`，辅助说明 `FONT_CAPTION` + `TEXT_SECONDARY`。

### 6.2 温度圆环（只读，TemperatureGauge）

> 2026-12-03 二次调整：只复刻逻辑，采用原生卡片布局，控件不叠放；温度分段配色。

| 项 | 规格 |
|---|---|
| 容器 | **不使用卡片**：圆环直接画在页面背景上，顶部是连接胶囊 + 电量圆环，下方一行预设/剩余/单位 |
| 形状 | **缺口环**：从左下 135° 起顺时针 270°，底部留 90° 缺口（两端圆头），不是整圆 |
| 尺寸 | 直径 `TEMP_RING_MAX_SIZE = 240` vp（比卡片版更紧凑） |
| 轨道 | 10vp 宽，中性色 `GAUGE_TRACK_CANVAS` |
| 当前温度 | 弧长 = 当前温度 / 上限（默认 100℃）；颜色 `TEMP_LOW/MID/HIGH`；数值 `FONT_HERO` 同色 + 单位 `FONT_CAPTION` |
| 预设标记 | 轨道上 `GAUGE_DOT_SIZE = 10` 圆点（角度 = 预设 / 上限，颜色随当前温度） |
| 状态胶囊 | 圆心下方 `FONT_CAPTION`，底 `GAUGE_TRACK`；完成态底 `SUCCESS` + `ON_ACCENT`；运行中胶囊下方追加阶段文案（`FONT_TINY` 强调色） |
| 底部信息行 | 左侧突出显示 `预设温度` + `FONT_DISPLAY` 粗体数值；右侧 `剩余 mm:ss`（`FONT_DISPLAY`，运行/冻结时显示）；最右 `℉/℃` 单位胶囊 |
| 禁用 | 未连接整体 `opacity 0.4`，不响应点击 |

绘制用 `Canvas`；圆环上不允许再叠按钮或文字（避免错位）。

### 6.3 模式按钮（三枚）

- 行内三等分，间距 8vp，高度 72vp，圆角 16vp。
- 结构：图标 24vp + 标签 `FONT_BODY`，纵向间距 6vp。
- 未选中：材质/`CARD_BG` 底 + `TEXT_SECONDARY`。
- 选中：`ACCENT_SOFT` 底 + `ACCENT` 图标与文字 + 1vp 强调色描边（仅选中态允许描边）。
- 顺序固定：`加热萃取 / 仅萃取 / 仅加热`（按截图文案，不得调换）。
- 工作中：非活动模式 `opacity 0.4` 且点击只提示。

### 6.3.1 电量圆环

- 右上角 `BATTERY_RING_SIZE = 44` 圆环，`ProgressType.Ring`，`strokeWidth = BATTERY_RING_STROKE`。
- 弧长 = 电量百分比；`SUCCESS` 正常、`WARNING` 低于低电量阈值。
- 圆心：充电时 `bolt` 图标，否则百分比（`FONT_TINY`）；未连接 `opacity 0.4`。

### 6.3.2 磁贴入口

- 两列等宽，高 `CONTROL_TILE_HEIGHT = 72`，圆角 `ROW_RADIUS`，底 `CARD_BG`。
- 结构：左标签 `FONT_BODY` 中等字重，右图标 `ICON_MD` 强调色。
- 本期磁贴：个性设置、预约设置、健康管理（三列等分，图标在上、标签在下）。
- 设备列表：已添加设备卡片 + 始终保留的“添加设备”虚线行，支持多设备。
- 标题栏右上角只有“更多设置”（设备名称 / 演示测试 / 本地数据）。

### 6.4 参数行与滚轮

- 每行：左侧标签 `FONT_BODY`，右侧当前值 `FONT_TITLE`，行高 56vp。
- 流速：滑杆下方 `低 / 中 / 高` 三等分标签（`FONT_TINY`，当前档强调色），滑杆值 0–4 步进 1。
- 点击行展开原生 `TextPicker`（滚轮），不自定义滚轮。
- 滚轮弹出层使用系统半模态/材质背景，不铺满全屏。
- 数值单位紧贴数字，字号 `FONT_CAPTION`。

### 6.5 弹窗与轻提示

| 类型 | 用法 | 规格 |
|---|---|---|
| 确认弹窗 | 开始、停止、断开、恢复默认、清除 | 原生 `AlertDialog`；标题 `FONT_TITLE`，正文 `FONT_BODY`；按钮"取消/确认"，危险操作用 `ERROR` 色 |
| 轻提示 | 未连接、工作中、保存成功/失败 | `promptAction.showToast`，不遮挡悬浮操作栏 |
| 加载 | 连接、提交温度、保存 | 半透明遮罩 + `LoadingProgress` + `FONT_BODY` 文案，禁止连点 |

### 6.6 电量与连接状态

- 电量：图标 16vp + 百分比 `FONT_CAPTION`；充电时图标替换为充电态，不使用动画闪烁。
- 电量未知（真实设备尚未上报）时整行隐藏，不显示 0%。
- 连接状态：8vp 圆点（成功/错误色）+ 文字，圆点与文字间距 6vp，放在状态卡左上或标题下方。

### 6.7 设备故障提示条

- 位置：控制页状态行与温度环之间，整行宽度。
- 规格：`ERROR_SOFT` 底（`ERROR` 12% 透明）+ `ROW_RADIUS` 圆角 + 12vp 内边距；图标 16vp + 文案 `FONT_CAPTION`，全部 `ERROR` 色。
- 触发：设备回包错误码 1–5（`PcmWorkErrorCode`），文案取 l10n 原文；为 0（normal）时不渲染。
- 只读提示，不拦截其它操作；不叠在卡片上，不遮挡悬浮操作栏。

### 6.8 连接方式开关（更多设置）

- 行式卡片：左侧两行文字（当前方式 `FONT_BODY` + 说明 `FONT_TINY`），右侧 `Toggle`，整行高 56vp 以上。
- 切换真实模式：先校验系统蓝牙与权限，失败时开关回弹并 toast；成功 toast“已切换连接方式，请重新搜索设备”。
- 真实模式下设备卡不显示“模拟”角标。

---

## 7. 状态视觉映射

| 设备状态 | 圆环 / 状态胶囊 | 模式按钮 | 紧急停止按钮 |
|---|---|---|---|
| 空闲中（已连接） | 常态；当前/预设温度 + `空闲中` | 三枚可用 | 可见但禁用（0.5） |
| 加热中 | 弧长随当前温度；胶囊 `加热中`；显示 `剩余` | “仅加热”选中，其余降透明 | 可用（`ERROR` 图标） |
| 加热萃取中 | 同上，胶囊 `加热萃取中` | “加热萃取”选中 | 可用 |
| 萃取中 | 同上，胶囊 `萃取中` | “仅萃取”选中 | 可用 |
| 完成态 | 胶囊显示完成文案（`SUCCESS` 底）；圆环颜色仍按当前温度 | 三枚可用 | 禁用 |
| 未连接 / 异常断连 | 整体 `opacity 0.4`，胶囊 `未连接`，数值冻结 | 全部禁用 | 隐藏（点连接胶囊重连） |

## 8. 动效基线

| 场景 | 时长/曲线 |
|---|---|
| 页面切换（HDS） | 280ms，仅平移 |
| 状态切换（选中/禁用） | 200ms `EaseOut`，淡入/描边渐变 |
| 温度拒绝回弹 | 150ms `EaseOut` |
| 按压反馈 | 100ms，缩放 0.96 |
| 倒计时刷新 | 每秒更新数字，不重排布局 |
| 加载出现 | 150ms 淡入，不做循环缩放 |

禁止：逐元素浮现、无限呼吸动画、滚动中错峰动画、音效与震动反馈（首期）。

---

## 9. 无障碍

- 可点区域 ≥40vp（推荐 48）；模式按钮整块可点。
- 正文对比度 ≥4.5:1；禁用态不只靠透明度，需同时降低描边/文字色。
- 字体缩放 1.3 倍时：温度数值自适应缩小，模式按钮文字允许两行省略。
- 温度圆环提供 ±1 点按替代拖动；所有图标按钮有 `accessibilityText`。
- 状态同时用文字表达，不依赖颜色。

---

## 10. 页面应用对照

| 页面 | 标题栏 | 卡片 | 悬浮操作栏 | 备注 |
|---|---|---|---|---|
| 设备列表 | 无标题栏大标题区 | 设备卡（材质） | 搜索设备 | 空态用插画 + 一句话说明 |
| 连接过渡页 | 极简，仅返回 | 无卡片 | 无 | 中心进度 + 阶段文案 |
| 控制首页 | 设备名 + 演示测试 | 无卡片：顶部连接/设备/电量行、温度圆环、模式按钮、两枚磁贴 | 无（紧急停止内嵌） | 一屏不滚动；温度只读 |
| 搜索设备 | 搜索设备 | 提示 + 结果行 | 搜索设备 / 搜索中 | 列表页空态加号进入 |
| 健康管理 | 健康管理 | 周/月/年切换 + 三个统计卡 + 柱状图（月=近 30 天细柱，首/中/末日期；年=近 12 个月） | 无 | 统计卡数值 = 当前柱状图总和 |
| 预约设置 | 预约设置 | 开关 + TimePicker + 模式 | 无 | 到点自动开始所选模式 |
| 更多设置 | 更多设置（首页磁贴进入，无标题栏动作） | 设备信息（名称/固件版本/硬件型号，紧凑 40vp 行）、演示测试、本地数据 | 无 | 清除本地设置二次确认 |
| 设置页 | 个性设置 + 恢复默认 | 分组卡片（温度 / 参数） | 保存 | 可滚动，底部避让 104vp |
| 演示测试 | 演示测试 | 场景列表行 | 无 | 每行右侧"恢复正常" |

---

## 11. 实施清单

- [x] `AppTheme` 落地本文令牌（间距、圆角、字号、语义色、强调色）
- [x] `MaterialPolicy` 工具类（能力检测 + type/level + 降级）
- [x] `module.json5` 开启 `ohos.arkui.UIMaterial.state`
- [x] `EntryAbility` 开启全屏布局
- [x] `FloatingActionBar` 组件（主/次/危险三态 + 材质兜底）
- [x] HDS 标题栏封装（渐变模糊 + 材质 + 菜单项）
- [x] `TemperatureGauge`（Canvas 只读：当前温度弧 + 预设标记点 + 状态胶囊 + 禁用态）
- [x] `ModeButtons`（默认/选中/禁用 + 工作中降透明）
- [ ] 卡片材质承载组件（材质不可用回落 `CARD_BG`）—— 自动高度卡片待用 `LayoutPolicy.matchParent` 方案补齐
- [ ] 弹窗与 toast 封装，统一文案来源
- [ ] 深色模式与 1.3 倍字体自查（M7 回归）
- [x] 材质关闭/不支持场景下全页面可用性走查（控制页、列表页、设置页）

---

## 12. 验收方式

不比对原应用截图，按以下可检查项验收：

1. 颜色、字号、间距全部来自第 2 节令牌，代码中无临时硬编码。
2. 每屏只有一个悬浮主操作，且位置、尺寸一致。
3. 材质关闭时所有按钮仍可见、可点；开启时有光感但不遮挡文字。
4. 三种运行模式的选中态唯一且明确；未连接/异常态全部禁用。
5. 温度圆环拖动与点按都能改值，拒绝时回弹。
6. 深色模式、1.3 倍字体、对比度检查通过。
7. 无卡套卡、无胶囊套胶囊、无材质叠实色。

---

## 13. 待确认

| 项 | 说明 |
|---|---|
| 强调色最终取值 | 当前 `#C4703C`；如需贴近设备实物可再调 |
| 是否提供外观设置页 | 首期默认跟随系统；若加，需定义主题色/光感强度入口 |
| 控制首页信息卡数量 | 当前为倒计时 + 参数摘要；若后续加"今日杯数"需同步规格 |
| 图标来源 | 优先系统 `sys.symbol.*`；缺失时自制 24vp 线性 SVG |
