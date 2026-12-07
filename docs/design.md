# HappyRun 设计规范（初稿）

> 状态：**设计基线草案**，随实现迭代。
> 视觉语言参考同作者的 `GDUT-Helper/docs/DESIGN.md`（其又参考 `FengHDSL/XJAU-Helper`，MIT）。只借鉴**视觉语法与原生材质用法**，不复用其业务代码与文案。
> 行为规格见 `docs/prototype.md`；执行标准与计划见 `AGENT.md`。
> 本文是**视觉唯一来源**：颜色、字号、间距、组件外观以本文为准。

---

## 1. 设计目标

1. **原生 HarmonyOS 质感**：沉浸光感、悬浮操作栏、按压缩放，不做"仿 iOS / 仿 Material"。
2. **单层视觉**：一张卡片只保留一层底，不出现"卡套卡""胶囊套胶囊"。
3. **状态优先**：用户进入控制页后 3 秒内能判断"连没连、在做什么、下一步能点什么"。
4. **光感可降级**：设备不支持或系统关闭材质时，界面依然完整可读、按钮可见。
5. **真实可辨**：未连接、未知、读取中等状态有明确标识，不伪装真实读数。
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
| `TAB_BAR_HEIGHT` | 56 | 底部悬浮导航栏高度 |
| `TAB_BAR_RADIUS` | 28 | 底部悬浮导航栏圆角 |
| `TAB_BAR_MARGIN` | 20 | 导航栏距屏底 |
| `TAB_BAR_SIDE` | 16 | 导航栏左右留白 |
| `CONTENT_BOTTOM_INSET_TABS` | 128 | 带底部导航的页面内容底部避让 |
| `CHIP_HEIGHT` / `CHIP_RADIUS` | 40 / 20 | 筛选与选项胶囊 |
| `FIELD_HEIGHT` | 44 | 表单输入框高度 |
| `STEPPER_BUTTON_SIZE` | 40 | 天数步进按钮 |
| `STAGE_BAR_HEIGHT` | 6 | 赏味时间条高度 |
| `BEAN_THUMB_SIZE` | 40 | 豆子卡片图标底色边长 |
| `SHEET_RADIUS` | 24 | 底部添加卡片上圆角 |
| `SHEET_HANDLE_WIDTH` / `HEIGHT` | 36 / 4 | 底部卡片拖拽条 |
| `CALENDAR_CELL_HEIGHT` | 44 | 统计月历日期格高度 |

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
- 在材质承载层的父容器上 `clip(true)`：会裁掉材质自己的边缘高光与阴影，胶囊两端出现硬边/月牙。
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

**统一封装**：胶囊类控件一律用 `components/GlassCapsule`（`@BuilderParam` 传内容），不在页面里重复写 `Toggle`。

| 用法 | `capsuleFill` / `solid` |
|---|---|
| 豆仓筛选胶囊、记录页全月胶囊 | `Track` / `Card`；全月选中态用 `solid: true` + `AccentSoft`，有实底就不再叠材质 |
| 容量 ml/oz、冰/热 | 整条轨道用 `Track` 材质，选中单元是实底 `ACCENT` 圆块（不走 `solid`，轨道保持材质） |
| 豆仓视图分段、排序圆按钮 | `Card` + `floating: true`（降级时补亮边与阴影） |
| 卡片内多选/选项胶囊 | 不挂材质，保持实底（避免材质层上盖不透明色与大量采样开销） |

---

## 4. 悬浮操作栏（Floating Action Bar）

根页面（设备 / 豆仓 / 记录）使用统一的**底部悬浮导航栏**（见 6.9）；详情页与表单不再出现导航栏。
每页仍然最多一个**悬浮主操作栏**：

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
- 圆心：百分比（`FONT_TINY`）；未连接 `opacity 0.4`。

### 6.3.2 磁贴入口

- 两列等宽，高 `CONTROL_TILE_HEIGHT = 72`，圆角 `ROW_RADIUS`，底 `CARD_BG`。
- 结构：左标签 `FONT_BODY` 中等字重，右图标 `ICON_MD` 强调色。
- 本期磁贴：个性设置、预约设置、健康管理（三列等分，图标在上、标签在下）。
- 设备列表：已添加设备卡片 + 始终保留的“添加设备”虚线行，支持多设备。
- 标题栏右上角只有“更多设置”（设备信息 / 本地数据）。

### 6.4 参数行与滚轮

- 每行：左侧标签 `FONT_BODY`，右侧当前值 `FONT_TITLE`，行高 56vp。
- 流速：滑杆下方 `低 / 中 / 高` 三等分标签（`FONT_TINY`，当前档强调色），滑杆值 **1–15** 步进 1（设备原生档位，默认 8），右侧显示档位数字。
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

- 电量：图标 16vp + 百分比 `FONT_CAPTION`；设备回包不含充电态，不显示充电图标，不使用动画闪烁。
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

### 6.9 底部悬浮导航栏（根页面）

> 2026-12-06 用户追加：设备列表、豆仓、记录同层，补底部悬浮导航栏；二次调整加入右侧圆形加号。

| 项 | 规格 |
|---|---|
| 位置 | 根页面内容之上，距屏底 `TAB_BAR_MARGIN = 20` + 手势区；左右 `TAB_BAR_SIDE = 16` |
| 尺寸 | 高 `TAB_BAR_HEIGHT = 56`，圆角 `TAB_BAR_RADIUS = 28`，整宽自适应 |
| 承载 | 透明 `Toggle(Button)` + `systemMaterial`（强调色 28% lightEffect）；材质不可用时 `CARD_BG` + 0.5vp 淡亮边 + 轻阴影 |
| 内容 | 胶囊内三等分：图标 `ICON_LG` + 标签 `FONT_TINY`，选中项强调色、未选中 `TEXT_SECONDARY` |
| 加号 | 胶囊右侧独立 56vp 圆形按钮（同材质/兜底），`plus` 强调色；点按打开底部添加卡片 |
| 文案 | 设备 / 豆仓 / 记录（不随页面标题变化）；加号 `accessibilityText = 添加` |
| 可见性 | 仅三个根页面可见；NavDestination（控制、设置、搜索等）与全屏模态不显示 |
| 避让 | 根页面滚动内容底部 `CONTENT_BOTTOM_INSET_TABS = 128` |
| 无障碍 | 每项 `accessibilityText`，可点高度 56 |

### 6.9.1 底部添加卡片（自定义 Sheet）

> 系统 `bindSheet` 在本机存在“内容内关闭不生效”的问题，改为根 Stack 内的自定义底部卡片（参考 GDUT-Helper）。

| 项 | 规格 |
|---|---|
| 结构 | 全屏遮罩（`SCRIM`）+ 底部卡片（上圆角 `SHEET_RADIUS = 24`、拖拽条 36×4） |
| 高度 | 菜单自适应内容；豆子表单 92%；设备 / 咖啡记录 64% |
| 关闭 | 点遮罩、点卡片内关闭按钮；表单保存/返回直接收起 |
| 菜单 | 添加咖啡豆 / 记录一杯咖啡，两行卡片（图标 + 标题 + 说明 + 右箭头）；两项都跳二级页面。添加设备保留在设备页的加号卡片。 |
| 表单 | 均自带标题栏（关闭 + 标题 + 保存），内容可滚动，键盘弹出时保持可操作 |

### 6.10 豆仓（根页面）

**首页头部**

- 大标题「豆仓」（无图标，遵循设备列表/记录的根页规范）；右侧书架/堆叠两段视图切换 + 排序圆形按钮（最近添加 / 烘焙日期 / 剩余量）。
- 视图切换与排序按钮用**系统沉浸材质**做底（`MaterialPolicy.capsuleMaterial` + 透明 `Toggle` 承载；不可用时回落 `CARD_BG` + 0.5vp 淡亮边 + 轻阴影）；选中态是 40vp 实底圆滑块，切视图时 220ms `EaseOut` 滑动，同时书架/堆叠两个视图 200ms 交叉淡入。
- 副标题：`货架上 N 包 · M 包正适饮 · 排序方式`；不再有库存概要卡和新鲜度统计卡。
- 三组筛选胶囊：开封状态 / SOE·拼配 / 烘焙度，使用原生菜单选择；无匹配时提供「清除筛选」。

**堆叠视图**

- 彩色卡片纵向叠放：卡片高 196vp、露出约 70vp 的头行（烘焙商 / 名称 / 拼配·烘焙度 / 阶段胶囊与熟成倍率胶囊），最下方卡片完整展开。
- 卡片质感：`palette` 纯色底 + 160° 渐变光泽层（顶部 14% 白 → 中部透明 → 底部 20% 黑）+ 1vp `#FFFFFF26` 发丝高光边 + `radius 18 / offsetY 6 / 20%` 柔和投影；内容层不可叠不透明底。
- 用户向下拖动时，卡片间距随滚动距离连续从 70vp 过渡到卡片高 + 12vp（约 160vp 滚动满展开；叠放视图底部预留 160vp 展开行程）；松手后按 0.5 进度阈值用 280ms `Curve.FastOutSlowIn` 吸附到叠放/展开，吸附结束后重置滚动基准。
- 叠放景深：后排卡片按索引轻微缩小（每层 −1.5%，最多 4 层），展开进度越高越回到 1.0，与间距插值同帧；卡片按下有 `ClickEffectLevel.LIGHT` 缩放反馈。切换豆仓视图会复位为叠放态并回顶。叠放态显示「上滑展开豆子列表」，展开态显示「收起豆子列表」。
- 卡片内：等效天数圆环（5vp 描边）、熟成剩余说明、`开封 · 常温/冷冻 · 剩余`；熟成倍率胶囊放在**右上角与阶段胶囊同组**（冷冻 `×0.1`、已开封常温 `×1.5`，未开封 `×1.0` 不显示），不塞进存放行；右侧为抠图豆袋（无图用半透明占位，占位块带 1vp 发丝边）。
- 卡片底色按索引循环使用 `BEAN_PALETTE`，文字统一白色；阶段/冷冻状态用深色半透明胶囊。
- 点按进入详情，长按删除。

**书架视图（默认）**

- 整体放在暖色面板（强调色 4.5% 底、`CARD_RADIUS`）里；三列豆袋 + 每条下方带高光/阴影的货架横线；豆袋下方为色点 + 名称，再一行「阶段 · 剩余 g」。
- 同样使用抠图透明 PNG（`Contain`，浅强调色底）；无图用「色块 + 白色标签」的默认豆袋（顶部封条 + 渐变光泽层 + 1vp 发丝边 + 阴影），提升实体质感。
- 「阶段 · 剩余 g」行尾在倍率非 1.0 时追加强调色 `×0.1 / ×1.5`（三列窄卡不放胶囊，避免挤压）。

**通用**

- 点按进入**豆子详情**；长按删除；底部不再保留「添加豆子」行，添加统一走右下角加号。
- 熟成阶段按存放状态折算：冷冻 ×0.1、已开封常温 ×1.5、未开封常温 ×1.0；「正适饮」按等效风味期计数。
- 赏味时间条只在详情/编辑页展示。
- 每张卡片：点按编辑，长按删除（原生确认弹窗）；列表末尾保留虚线「添加豆子」行；无豆子时用虚线空态卡。

**赏味时间条（`BeanStageBar` / 熟成进度）**

- 三段：养豆（浅强调色）→ 风味期（`WARNING`）→ 衰退（`GAUGE_TRACK`）；详情页的「熟成进度」按等效天数定位标记。
- 进度标记：条下 `arrowtriangle_up_fill`，按「烘焙后经过天数 ÷ 总天数」定位；下方文案 `养豆中 · 再养 N 天` / `最佳赏味期 · 剩 N 天` / `风味衰退期 · 已过 N 天`。
- 编辑页预览额外显示「养豆 / 赏味期 / 衰退」三段小标签。

**新增 / 编辑表单**

- 豆子编辑为 `NavDestination` 二级页面：HDS 原生返回 + 标题栏右侧保存；内容顶部避让 96vp。
- 豆子详情（`BeanDetailPage`，原样式）：
  - 全宽图片 Hero（300vp）：渐变底 + 返回/更多**沉浸光感玻璃按钮**（`GlassCapsule` + `CapsuleFill.OnImage`，材质不可用时回落 86% 半透明白 + 发丝亮边 + 轻阴影）；原图 `Cover`，抠图 `Contain` 且靠右（避免透明 PNG 被拉伸），无图用居中自制豆袋卡。
  - Hero 与下方信息卡**不做叠压**：Hero 直角收尾，信息卡整块贴在其下方，保持原生列表的直上直下。
  - 下方信息卡：名称、价格/克价、分类/豆组成标签、风味胶囊；存放状态（当前胶囊 + **熟成倍率胶囊 ×0.1/×1.5 + 一句倍率说明** + 倒序时间轴）；豆子详情 2 列网格（产地/烘焙度/庄园/处理法/豆种/海拔/烘焙商/拼配成分）；烘焙信息（烘焙日期 + 赏味时间条）。
  - 赏味时间条按熟成等效模型（冷冻 ×0.1 / 已开封常温 ×1.5 / 未开封 ×1.0）计算阶段与进度。
  - 底部固定栏：剩余 / 共计 + 「记一杯」（预选本豆）。
  - 更多菜单：编辑豆子 / 删除豆子。
  - 编辑页顶部「豆子图片」卡：未设置时上传入口；已设置时可更换/移除，图片复制到应用沙箱后持久化。
  - 选图后自动调用 CoreVisionKit 主体分割抠出豆袋/豆罐，输出透明 PNG（`_cut_` 文件名）；设备不支持或未识别时回退原图并提示。抠图中显示 Loading，保存按钮等待抠图结束。
- 分组顺序：豆子图片 → 基本信息（名称、**分类与豆组成同一行**）→ **存放状态**（开封/未开封、冷藏/未冷藏 + 实时熟成倍率 `×0.1 / ×1.5 / ×1.0`；保存时状态变化追加时间轴）→ 规格与价格（克数、**剩余克数**、价格、实时克价）→ 产地信息（产地、庄园、豆种、海拔、**烘焙商**、**拼配成分**）→ 处理与烘焙（处理法多选、烘焙度：极浅烘 / 浅烘 / 中烘 / **中深烘** / 深烘）→ 养豆与赏味（烘焙日期 + 自动阶段提示 + 时间条预览；不再提供养豆/赏味时长步进）→ 风味描述（**标签输入域**：`GAUGE_TRACK` 凹槽内放 `CARD_BG` 标签胶囊 + 透明输入框 + 轻量加号，回车或加号添加）。
- 剩余克数留空按整包处理；新建咖啡记录扣减、删除记录退回。
- 选项胶囊（与模式/品类统一）：选中 `ACCENT_SOFT` 底 + `ACCENT` 文字 + 1vp 强调色描边 + `WEIGHT_MEDIUM`；未选中 `GAUGE_TRACK` 底 + `TEXT_SECONDARY`；点击带 `ClickEffectLevel.LIGHT` 按压缩放。
- 输入框 `FIELD_HEIGHT = 44`、`GAUGE_TRACK` 底、`SPACE_MD` 圆角；天数用 − / + 40vp 步进按钮。
- 保存：底部 `FloatingActionBar`（主操作）+ 顶栏「保存」双入口；校验名称、克数 > 0、价格 ≥ 0；保存后关闭模态并立即刷新列表与概要。

### 6.11 记录（根页面）

- 顶部：大号月份 + 年份；右侧为上一月/下一月切换。
- 月历：周日为首列，7 列等宽；日期格 44vp 高、`SPACE_MD` 圆角；选中 `ACCENT`、有记录时底部 4vp 圆点。
- 「咖啡记录」：左侧标题 + 右侧「全月 / 今天」单胶囊（全月为选中态：`ACCENT_SOFT` 实底 + `ACCENT` 字；今天/所选日期为未选中态，用沉浸材质底）；单击在两种作用域间切换。
- 记录列表作用域：**今天**（默认）或**全月**；点日历某天时列表同步切到那一天，胶囊标签显示「今天」或「M月D日」。全月模式下每行显示日期，单日模式显示时间。
- 今日摄入卡：闪电图标 + 标题 + 大号咖啡因数值 + 百分比 + 记录数；右上「上限 400 mg」**只读提醒**（固定 `CoffeeLimits.CAFFEINE_MG`，不做下拉/不可调）；三条进度条：咖啡（mg/400mg）、糖量（g/50g）、热量（kcal/500kcal）。
- 上限右侧三角按钮控制当日统计卡片展开/收起（**默认收起**，220ms `EaseOut`：透明度 + 上移 4vp 过渡，三角同步旋转 180°）：今日（或当日期）杯数、平均每杯咖啡因、热量、糖量、首杯时间、末杯时间六格；无数据显示「—」；卡底固定脚注「适量饮用；参考上限基于常见单日建议值，因人而异。」
- 记录列表：豆子名 / 未关联、日期（全月模式）、粉量 + 咖啡因 + 糖 + 热量；右侧删除（确认后退回豆仓剩余）。
- 数据来自独立的手动 `CoffeeLog`，不做自动估算；杯数统计仍在控制页「健康管理」。
- 记录行展示：饮品名（无则豆子名/「咖啡」）、时间、品类、容量、咖啡因/糖/热量。
- 点按记录行打开底部「记录详情」卡片：日期/时间、品类/容量/冷热/模板标签、咖啡因/糖/热量三宫格、关联豆子与粉量、花费、评分、备注、删除记录；点遮罩或关闭按钮收起。

### 6.12 添加咖啡记录（二级页面）

- `NavDestination`：标题「添加咖啡」、原生返回、右上角书签（快捷模板开关）；底部固定「保存记录」主按钮。
- 时间与名称：日期/时间（点击弹原生日期/时间选择器）+ 饮品名输入；不包含照片贴纸。
- 品类与规格：美式 / 拿铁 / 手冲 / Dirty / 冷萃 / 超萃 / 澳白（4 列网格，选中填参考咖啡因/热量；生椰拿铁仅保留旧记录标签）；**容量改为手输，ml/oz 与冰/热都是「沉浸材质轨道 + 平移选中滑块」的分段控件**（44vp 圆形单元 / 冰热等分单元、胶囊轨道、`SEGMENT_INSET = 2`、字号 `FONT_BODY`、200ms `EaseOut` 平移，与豆仓视图切换同一套动效）；容量在 ml/oz 切换时换算。
- 咖啡 / 糖量 / 热量三张卡**同构**：① 标题行（左标题 + 右下大号数值 + 单位）；② 步进行（− 滑块 +，步长 15mg / 5g / 25kcal）；③ 预设胶囊（咖啡因 40/63/75/95/120/150/200；糖 无糖/5/10/15/20/35/50g；热量 未填/50…300）；④ 提示行（咖啡因、热量给当前品类参考值，糖量给操作提示）。预设选中态与全站一致：`ACCENT_SOFT` + `ACCENT` + 1vp 描边。
- 可选信息：关联豆子（Select，关联后保存扣减 18g）、花费、喜欢程度（5 心）、备注、添加到快捷模板。
- 旧记录没有扩展字段时按默认值显示，不影响统计。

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
| 页面切换（HDS） | `HdsNavDestination.systemTransition(SLIDE_RIGHT)`，原生左右滑入滑出 |
| 根页切换（设备/豆仓/记录） | 根 `Swiper` + 280ms 水平位移动画；底栏点击与左右滑动切换，选中态同步 |
| 底部添加卡片 / 记录详情 | 250ms 自底部滑入；遮罩淡入 |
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
| 控制首页 | 设备名（HDS 原生返回键在标题左侧） | 无卡片：顶部连接/设备/电量行、温度圆环、模式按钮、两枚磁贴 | 无（紧急停止内嵌） | `NavDestination`；一屏不滚动；温度只读 |
| 搜索设备 | 搜索设备 | 提示 + 结果行 | 搜索设备 / 搜索中 | 列表页空态加号进入 |
| 豆仓（根） | 无标题栏，大标题区 | 概要卡 + 新鲜度卡 + 豆子卡（剩余条） | 无（新增在标题区与底栏加号） | 与设备、记录同级；筛选标签置顶 |
| 豆子详情 | 无标题栏（Hero + 圆形返回/更多） | Hero + 信息卡 + 时间条 + 底部剩余栏 | 记一杯 | 点豆仓卡片进入；更多菜单编辑/删除 |
| 豆子编辑 | HDS 原生标题栏 | 分组表单卡 + 时间条预览 | 标题栏保存 | 二级页面；添加/编辑共用 |
| 添加咖啡 | HDS 原生标题栏 | 时间/名称、品类规格、咖啡/糖/热量、可选信息 | 保存记录 | 二级页面；无照片贴纸；容量 ml/oz |
| 记录（根） | 无标题栏，大标题区 | 月历 + 咖啡记录 + 今日摄入卡 + 记录列表 | 无（底栏加号记录） | 手动摄入记录；列表全月/今天切换 |
| 健康管理 | 健康管理 | 周/月/年切换 + 总杯数卡 + 柱状图 | 无 | 控制页磁贴进入；与记录根页区分 |
| 预约设置 | 预约设置 | 开关 + TimePicker + 模式 | 无 | 到点自动开始所选模式 |
| 更多设置 | 更多设置（首页磁贴进入，无标题栏动作） | 设备信息（名称/固件版本/硬件型号，紧凑 40vp 行）、本地数据 | 无 | 清除本地设置二次确认 |
| 设置页 | 个性设置 + 恢复默认 | 分组卡片（温度 / 参数） | 保存 | 可滚动，底部避让 104vp |

---

## 11. 实施清单

- [x] `AppTheme` 落地本文令牌（间距、圆角、字号、语义色、强调色）
- [x] `MaterialPolicy` 工具类（能力检测 + type/level + 降级）
- [x] `module.json5` 开启 `ohos.arkui.UIMaterial.state`
- [x] `EntryAbility` 开启全屏布局
- [x] `FloatingActionBar` 组件（主/次/危险三态 + 材质兜底）
- [x] `FloatingTabBar` 底部悬浮导航（设备 / 豆仓 / 记录，材质 + 兜底）
- [x] 豆仓根页与 `BeanStageBar` 赏味时间条
- [x] 「记录」独立根页（原统计页改名；杯数统计仍归健康管理）
- [x] 控制页改用 `HdsNavDestination`，返回键由 HDS 原生标题栏提供
- [x] 豆子剩余克数、剩余条与咖啡记录自动扣减/退回
- [x] 记录页月历 + 手动咖啡摄入记录
- [x] 底部加号（添加咖啡豆 / 咖啡记录）与自定义底部菜单卡片；设备添加卡片保留在设备页
- [x] 豆子详情页 + 添加咖啡二级页面（ml/oz 容量、热量/糖/咖啡因滑杆）
- [x] 豆子图片上传（相册 → 沙箱持久化）与详情/列表展示
- [x] 咖啡记录详情底部卡片
- [x] 二级页面 `SLIDE_RIGHT` 系统过渡 + 根页 Swiper 水平切换动画
- [x] 堆叠卡片滚动展开/收起动画
- [x] 咖啡品类扩展（手冲/Dirty/冷萃/超萃）
- [x] 豆子照片自动抠图（CoreVisionKit 主体分割）与透明 PNG 展示
- [x] 豆子存放状态（开封/冷藏）与时间轴、烘焙商、拼配成分
- [x] 豆仓堆叠卡片 / 书架视图、三组筛选与排序（书架为默认，含默认豆袋质感）
- [x] 详情页深色 Hero + 熟成进度（等效天数/速度）+ 封面操作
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
