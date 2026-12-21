# HappyRun 原型规格 —— 全量逆向汇总
> **注**：当前应用只保留真实 BLE 形态；演示/模拟相关条目已从本期规格移除，保留的逆向与协议事实仅作行为参考。


> **基线**：`HappyGo_1.0.7.apk`（Flutter 3.11.4 stable / arm64，包名 `com.timeyaa.flutter_coffeecup2`）
> **分析方法**：`blutter` 反汇编（`libapp.so` AOT）+ 对象池（`pp.txt`/`objs.txt`）+ 本地化消息表 + 二进制 `AndroidManifest.xml`（AXML）解析 + Flutter 资源清单
> **本文件定位**：**逆向事实（A/B）** 与 **本期原型规格（C/D）** 的唯一行为来源；视觉规范见 `docs/design.md`，执行标准与计划见 `AGENT.md`
> **最后更新**：2026-12-04（全量逆向重写）

---

## 0. 提取范围、方法与可信度

### 0.1 分析产物（本次实际使用）

| 产物 | 内容 | 用途 |
|---|---|---|
| `blutter-output/asm/`（84 MB） | 全部 Dart 类/方法/构造函数反汇编，含字符串与字段注释 | 类结构、方法名、默认值、调用关系 |
| `blutter-output/pp.txt`（2.3 MB） | 对象池字符串 | 文案、路由、表结构、URL、常量、日志 |
| `blutter-output/objs.txt`（632 KB） | 运行期对象快照 | **枚举名与数值**、常量对象 |
| `generated/intl/messages_zh.dart` | 简体中文消息表 | 全量中文文案（302 条可完整还原） |
| `AndroidManifest.xml`（AXML） | 包名、版本、SDK、权限、Activity | 平台事实 |
| `resources.arsc` + `res/*` | Android 资源 | 图标/启动图/权限说明等 |
| `assets/flutter_assets/` | 字体、图片（2x/3x/4x）、音频、NOTICES | 素材清单（**不复制**，仅登记） |

### 0.2 可完整提取 / 不可完整提取

**可完整提取（A）**：枚举名与数值、路由名、数据库 DDL、模型字段名、默认参数值、全部中文文案、Manifest 事实、资源清单、URL、BLE UUID、协议重试参数、页面/方法名、日志文案。

**不可完整提取（B/—）**：
- 原始 Dart 源码结构不会还原，方法体是符号化汇编；控制流需按调用与字符串推断。
- BLE 具体命令字节（命令号、负载布局）大部分是数值常量，需逐函数跟踪寄存器才能确证，本期以真机日志复核为准，标为 B。
- 部分页面视觉/布局细节依赖运行时渲染；本文只记录可验证的行为与文案。
- 埋点/第三方 SDK 内部逻辑不展开。

### 0.3 证据分级（沿用）

| 级别 | 含义 |
|---|---|
| **A 静态已确认** | 枚举值、方法调用顺序、文案原文、表结构、路由、字段名可直接读出 |
| **B 静态线索** | 分支/常量明确，但触发时机、单位或具体形态存在歧义 |
| **C 本期决策** | 用户已明确选择，**允许与 APK 不同** |
| **D 原生设计** | 用 ArkUI 重新组织界面，不是原应用视觉复刻 |

---

## 1. APK 事实（A）

| 项 | 值 |
|---|---|
| 包名 | `com.timeyaa.flutter_coffeecup2` |
| 应用版本 | `versionName = 1.0.7`，`versionCode = 15` |
| min / target / compile SDK | **24 / 35 / 36** |
| ABI | `arm64-v8a`、`armeabi-v7a`、`x86_64` |
| 原生库 | `libapp.so`（Dart AOT）、`libflutter.so`、`libdatastore_shared_counter.so` |
| 主 Activity | `com.timeyaa.flutter_coffeecup2.MainActivity`（`launchMode=1` 单顶、`screenOrientation=1` 竖屏、`windowSoftInputMode=16`） |
| 其他 Activity | `io.flutter.plugins.urllauncher.WebViewActivity`（站内打开网页） |
| 包内文件 | 530 个（含 3 ABI 原生库）；图片资源 74 类（2x/3x/4x）、4 个提示音、字体 `NotoNaskhArabic` |
| 语言 | ar / en / es / ja / ko / pt / vi / **zh** / zh_TW（9 套本地化消息表） |
| 应用名（文案） | `appTitle` = 快乐随行；`logoTitle` = 香之君 |
| 支持产品线（A） | `PCM03` / `PCM03S` / `PCM03SMAX` / `PCM03SPRO` / `M14` / `M14PRO`（页面与 CDN 路径均有对应） |

**权限（Manifest 原文顺序）**：
`INTERNET`、`WRITE_EXTERNAL_STORAGE`、`READ_EXTERNAL_STORAGE`、`ACCESS_FINE_LOCATION`、`ACCESS_COARSE_LOCATION`、`BLUETOOTH`、`BLUETOOTH_SCAN`、`BLUETOOTH_CONNECT`、`BLUETOOTH_ADMIN`、`ACCESS_NETWORK_STATE`，以及自用 `com.timeyaa.flutter_coffeecup2.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`。

**依赖（A，来自插件注册表与 Manifest provider）**：
- 原生插件：`flutter_blue_plus`（BLE）、`sqflite`（数据库）、`shared_preferences`、`path_provider`、`url_launcher`、`webview_flutter`、`flutter_email_sender`、`share_plus`、`permission_handler`、`just_audio` + `audio_session`、`data_store`（`libdatastore_shared_counter.so`）
- 纯 Dart：`fluro`（路由）、`redux`（状态）、`excel`（导出）、`fl_chart`（图表）

---

## 2. 应用架构（A/B）

```
lib/
├─ main.dart / app/main_app.dart      Flutter 启动、主题、路由初始化
├─ routers/                           fluro：Routes / Application / Handler
├─ redux/                             AppState + Actions/Reducers
├─ model/
│  ├─ device/                         BaseDevice(ec_kit) 派生：Device / PcmDevice / UpgradeDevice
│  │                                  BatteryLevel / HeatingState / DeviceInfo / DeviceAppoint …
│  ├─ db/                             sqflite provider：device / preset / cups
│  ├─ file/send_file.dart             OTA 文件发送
│  └─ temperature_unit.dart           温度单位
├─ pages/                             页面（见附录 B 路由与页面清单）
├─ widget/                            PCM/M14 主屏、圆环滑杆、图表、弹窗、Loading 按钮
├─ util/                              BLE、权限、弹窗、toast、定时器、版本、AES、音频
└─ generated/intl/                    9 套本地化消息
```

**状态管理（A）**：
- Redux `AppState` 持有 `countdownTime`、`locale`、`MyThemeMode` 等；Action 见下：
  `CountdownTimeAction`、`AppointAction`、`UpdateDbDeviceInfoAction`、`LocaleAction`、`UpdateTempsAction`、`ThemeModeAction`、`UpdateUpgradeDeviceStateAction`、`AddUpgradeDeviceAction`、`ClearUpgradeDeviceListAction`、`RemoveUpgradeDeviceAction`、`RemoveUpgradeLostDeviceAction`。
- 设备对象（`BaseDevice`）持有 `baseStore`、`bleDevice`、`state`、`deviceInfo`，把 BLE 回调写入 store。

**路由（A，28 条，fluro `define`）**：见附录 B。

**本地数据库（A）**：`tmy_ec.db`（sqflite），见第 5 节。

---

## 3. 枚举（A，`objs.txt` 直接读出）

| 枚举 | 值（名称=数值） |
|---|---|
| `WorkMode` | hotWater=0, hotExtraction=1, extraction=2 |
| `BrewMode`（0x02 首字节，真机确认） | heat=0, heatAndExtract=1, extract=2 |
| `PcmMode`（APK 预约枚举） | hotExtraction=0, hotWater=1, onlyExtraction=2 |
| `ReservationMode`（0x23 首字节） | heatAndExtract=0, heat=1, extract=2 |
| `PcmDeviceState` | standby=0, hotExtractioning=1, hotExtractionComplete=2, coldExtractioning=3, coldExtractionComplete=4, hotWatering=5, hotWaterComplete=6 |
| `WorkErrorCode` | normal=0, dryBurning=1, shortCircuit=2, openCircuit=3, lowBatteryHot=4, lowBattery=5 |
| `PcmWorkErrorCode` | normal=0, dryBurning=1, batteryOverheating=2, heatingShortCircuit=3, lowBatteryHot=4, lowBattery=5 |
| `ConnectResultType` | connected=0, notFindDevice=1, btNotOpen=2, upgradeDevice=3 |
| `DeviceConnectionFailure` | bluetoothOff=0, notFound=1, timestampTimeout=2, disconnected=3, servicesUnavailable=4 |
| `DeviceState` | standby=0, heating=1, finishedHeating=2, keepingWarm=3, finishedKeepingWarm=4, coolingDown=5 |
| `ChargeState` | noCharging=0, charging=1, chargingFull=2 |
| `TipMode` | silent=0, alarm=1 |
| `AppointMode` | turnOn=0, turnOff=1 |
| `UpgradeState` | notStart=0, connectingUpgradeDeviceFailure=4, sendPreparing=5, sending=6, sendCompleted=7, sendFailure=8, commandException=9 |
| `UpgradePageState` | deviceNeedUpgrade=0, deviceIsLatestVersion=1, deviceUpgrading=2, connectingUpgradeDevice=3, connectDeviceFailedRetry=4, loadingFirmwareInfo=5 |
| `PcmProtocolMode` | unknown=0, tryingNew=1, tryingLegacy=2, xor=3, legacy=4 |
| `MyThemeMode` | pcm=0, smartMug=1 |

> 注意手动启动与预约不是同一套模式字节：**`0x02` 首字节按 `BrewMode`（0=仅加热、1=加热萃取、2=仅萃取）**；**`0x23` 预约首字节按 `ReservationMode`（0=加热萃取、1=加热、2=仅萃取）**。两者都必须从 UI `WorkMode` 显式映射，不能互相直传。

---

## 4. 模型与默认参数（A/B）

### 4.1 设备与参数模型

| 类 | 字段（A） | 说明 |
|---|---|---|
| `BaseDevice`（ec_kit） | `baseStore`、`deviceInfo`、`bleDevice`、`state` | 蓝牙设备基类 |
| `BaseDeviceInfo` | `mac`、`name` | 设备信息基类 |
| `DeviceInfo` | 继承 `BaseDeviceInfo`；另有 productId / protocolType / encryptId 等（B，来自扫描解析日志） | 设备信息 |
| `PcmDevice` | `batteryLevel` 等，继承 `BaseDevice` | PCM 设备模型 |
| `BatteryLevel` | `level`、`chargeState` | 电量与充电态（PCM03S-MAX 回包未携带充电态） |
| `DeviceAppoint` | `mode`(AppointMode)、`pcmMode`(PcmMode)、`hour`、`minute`、`tipMode`(TipMode)、`beepIndex` | 预约（设备侧） |
| `ExtractionTime` | `min`、`max`、`time` | 萃取时间 |
| `ExtractionPressure` | `min`、`max`、`pressure` | 流速 |
| `SoakingTime` / `StandstillTime` | `min`、`max`、`time` | 预浸泡 / 停顿 |
| `DeviceMaxMinValue` | 两个 double（默认 **208 / 100**） | PCM 温度上下限（华氏） |

### 4.2 PCM 设备构造默认值（A，`pcm_device.dart` 构造函数常量）

| 参数 | 默认 min / max / value | 说明 |
|---|---|---|
| `StandstillTime` | 0 / 20 / 0 | 停顿 0–20s |
| `SoakingTime` | 0 / 20 / 0 | 预浸泡 0–20s |
| `ExtractionTime` | **60 / 360 / 60** | AOT 构造器默认（min/max/value），本期范围见 §10.10 |
| `ExtractionPressure` | 1 / 15 / 8 | 流速 1–15（设备原生档位，8 为中间默认） |
| `DeviceMaxMinValue` | 100 / 208（℉） | 约 38–98℃ |
| 命令重试 | `resendTimes = 3`、`timeout = 4` | `PcmDevice` 写命令的默认重发与超时 |

### 4.3 数据表模型（A）

| 类 | 字段 |
|---|---|
| `CupInfo` | `id`、`account`、`deviceId`、`cups`、`time`（表另有 `type`） |
| `PresetInfo` | 对应 `preset` 表：`id`、`account`、`device_id`、`name`、`temp`、`state` |
| `DbDeviceInfo` | 对应 `device` 表：`id`、`account`、`device_id`、`device_name`、`connect_time`、`product_type`、`product_name` |
| `CupHistoryExportRow` | 导出 Excel 的行（序号/设备 ID/日期/杯数，A 文案见 `exportHistoryHeader*`） |

---

## 5. 本地存储（A）

**数据库**：`tmy_ec.db`（sqflite），建表语句原文：

```sql
CREATE TABLE IF NOT EXISTS preset (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  account TEXT,
  device_id TEXT,
  name TEXT,
  temp INTEGER,
  state INTEGER
);

CREATE TABLE IF NOT EXISTS device (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  account TEXT,
  device_id TEXT,
  device_name TEXT,
  connect_time TEXT,
  product_type INTEGER,
  product_name TEXT
);

CREATE TABLE IF NOT EXISTS cups (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  account TEXT,
  device_id TEXT,
  cups INTEGER,
  time INTEGER,
  type INTEGER
);
```

- `preset`：温度预设（名称 + 温度 + 是否当前），支持“添加预设 / 删除预设 / 切换预设”（文案 `addPreset`、`delPretempTip`、`changePresetTempTip`、`lastSelected`、`presetName`、`presetNameTip`、`presetNameTooLong`）。
- `device`：账号下已连接过的设备（设备 ID、名称、连接时间、产品类型/名称），用于“我的设备”列表与“切换设备”。
- `cups`：按设备记录杯数（`cups`、`time`、`type`），健康管理/历史与导出使用。
- 另有 DataStore 计数器插件（`libdatastore_shared_counter.so`）与 `shared_preferences`（语言、主题等偏好，B）。

---

## 6. BLE 与协议（A/B）

**设备识别（A + 真机实证）**：扫描名 / 产品前缀 `BL_PCM03`、`M14PRO`（**真机实测**：PCM03S-MAX 广播的是工厂名 `Hi-t-1292G0_405A`，官方 App 显示为 `PCM03_405A`，故前缀同时接受 `PCM03`/`M14`，并支持“厂商 ID `0xFFFF` + 6 字节厂商数据 + 可连接”的工厂名兜底匹配）；扫描解析日志包含 `advName`、`mac`、`rssi`、`manufacturerData`、`productId`、`protocolType`、`encryptid`。

**UUID（A）**：
- 主服务/特征短 UUID：`FFF0`（服务）、`FFF1`（通知）、`FFF2`（写入）
- 通知描述符：`00002902-0000-1000-8000-00805f9b34fb`（CCCD）
- 写类型：`withoutResponse`（B）

### 6.1 帧格式（A）

`PcmProtocolCodec._validate` 对每一帧做三项硬校验，可据此确定线格式：

| 下标 | 含义 | 证据 |
|---|---|---|
| 0 | 魔数：**App 发送固定 `0x7F`，设备回包固定 `0x7E`**（真机抓包） | `_validate` 接受两者；官方 App 只发 `0x7F` |
| 1 | 长度高 6 位 + 高 2 位分片标志：`0x40` 首片 / `0x80` 中间片 / `0xC0` 末片 | `(data[1] & 0x3F) << 8 \| data[2] == data.length`；真机 `7e 40 14 …` / `7e c0 14 …` |
| 2 | 长度低 8 位 | 同上 |
| 3 | 校验和 = 除本字节外全部字节之和的低 8 位（**含分片标志字节**） | `_validate` 求和跳过下标 3 |
| 4 | 命令号（`BleCommand.command`） | `BaseBlePack.command` + 各 `PcmBlePack` 构造 |
| 5.. | 负载 | 各 `_onGet*` 按下标取值 |

> 真机结论（2026-12-06，官方 App logcat 抓包）：`0x7F` 帧**不带** 4 字节 XOR 尾巴，长度字段就是整帧字节数。XOR 变体在本机型的固件上未出现，仅作为旧固件回退保留。

长度字段统计整帧字节数（含帧头与命令号），上限 `0x3FFF`。

### 6.2 XOR 变体与 rollingCode（A/B）

`PcmDevice._usesXor` 在 `PcmProtocolMode` 为 `tryingNew` / `xor` 时返回 true，`PcmProtocolCodec._encode` 的动作为：

1. 在整帧之后追加 4 字节：`randomA`、`randomB`、`rollingCode>>8`、`rollingCode&0xFF`；
2. 把长度字段改为「原长 + 4」；
3. 重算校验和：`((sum(帧, 跳过下标 3) + randomA + randomB + rcHi + rcLo) & 0xFF) ^ randomA ^ randomB`；
4. `rollingCode` 以 `checkValueInInterval(1, 65535)` 约束递增。

回退 `legacy` 时不追加、不混淆。**真机实测**：PCM03S-MAX（固件 0.0.2）对 0x7F+XOR 尾巴的帧不回包，只接受 `0x7F` + 普通校验和；因此 XOR 仅作为旧固件回退档。

### 6.3 命令表（A：命令号来自 `Obj!BleCommand` 实例，方法来自 `PcmBlePack` 静态方法）

| 命令号 | 方法 | 方向 | 负载 | 级别 |
|---|---|---|---|---|
| `0x00` | `getDeviceState` | 读 | 空；回包见 6.4 | A |
| `0x02` | `setWorkState` | 写 | 2 字节 `[模式, 开关]` | B |
| `0x04` | `setTime` | 写 | 7 字节：`[星期(1-7，周日=7), 月, 日, 年-2020, 时, 分, 秒]`（真机抓包） | A |
| `0x06` | `getCups` | 读 | 空 | A |
| `0x08` | `getDeviceInfo` | 读 | 空 | A |
| `0x15` | `getTempSetting` | 读 | 空；回包 `[min℉, max℉, 预设℉]`（真机：`64 cc c5` = 100/204/197） | A |
| `0x16` | `setTempSetting` | 写 | 1 字节（华氏） | A |
| `0x17` | `getDeviceWorkParam` | 读 | 空；回包见 6.4 | A |
| `0x18` | `setDeviceWorkParam` | 写 | 4 字节 `[流速, 预浸, 停顿, 萃取]`（真机 / 第三方 Web 控制器一致） | A |
| `0x19` | `getTodayCups` | 读 | 空 | A |
| `0x20` | `reset()` 主体 | 写 | `reset()` 时为 6 字节 0；保存参数后不补发 | B |
| `0x23` | `setAppointment` | 写 | 2 字节 | B |
| `0x24` | `getAppointment` | 读 | 空 | A |
| `0xA0` | 未定位 | — | — | B |

APK 历史逆向证据：`reset()` 依次发送 `0x20`(6 字节 0) → `0x23`(2 字节) → `0x02` → `0x19` → `0x17`（复位后顺带刷新今日杯数与工作参数）；`setWorkState()` 之后同样跟随 `0x19`/`0x17`（B，但命令号归属为 A）。

**本期复位（C）**：实际仅下发 `0x20`（6 字节 0）与 `0x23`（2 字节 0），随后读 `0x15`/`0x17`；仅在回读有效时采用设备实际值。该序列待真机核验。

**模式字节按真机抓包（CeraLib `BrewMode`，A）**：`0x02` 首字节 `0 = 仅加热 / 1 = 加热后萃取 / 2 = 仅萃取`。旧实现误用了 APK `PcmMode` 的预约顺序（0=加热萃取、1=加热），导致“加热萃取”只加热、“仅加热”反而萃取。映射表：

| 界面 `WorkMode` | `0x02` 设备字节 |
|---|---|
| hotWater(0) 加热 | 0（HEAT） |
| hotExtraction(1) 加热萃取 | 1（HEAT_AND_EXTRACT） |
| extraction(2) 萃取 | 2（EXTRACT） |

> 预约用的 `0x23` 首字节仍是 `0=加热萃取 / 1=加热 / 2=仅萃取`（`ReservationMode`），不要和 `0x02` 的 `BrewMode` 复用同一个枚举。

### 6.4 通知/回包负载（真机 + 第三方 Web 控制器 v1.2.0 对照）

| 命令 | 负载布局 | 说明 |
|---|---|---|
| `0x00` 设备状态 | `[固定 0x01, 电量, 机型相关, 水温℃, PcmDeviceState, PcmWorkErrorCode, …]` | 首字节恒为 `0x01`，**不是充电态**（未充电/充电时相同）；本机 `[1]=0x55`（85%）、`[3]=0x22`（34℃）、`[4]=0`（待机） |
| `0x15` 温度设置 | `[min℉, max℉, 预设℉]` | 单位华氏，`min`/`max` 写入 `DeviceMaxMinValue` |
| `0x17` 工作参数 | `[流速, 预浸, 0, 0x0a, 停顿, 0, 0x0a, 萃取, 0x1e, 0xfa, 0x01, 0x0f]` | 流速 `[0]`、预浸 `[1]`、停顿 `[4]`、萃取 `[7]`（真机 + 第三方 Web 控制器一致） |

> 充电态：APK 里有 `ChargeState` 枚举，但 PCM03S-MAX 的 `0x00` 回包中没有可验证的充电字段（真机与第三方 Web 控制器均不解析）。App 只用 `BatteryLevel.level`，不显示“充电中”。

错误码 1–5 触发弹窗，文案见 §附录 A 的 `dryBurningTip` 等。

### 6.5 分包与重组（A/B）

- `FragStatus`：`noFrag / fristPack / fraging / lastPack`（A，枚举名与数值）。
- 重组：首个分片清空缓冲，后续分片追加，`lastPack` 后交给解析（A：`Device._onGetDeviceInfo` 的状态机）。
- 帧头已带总长度（12 位），因此实现侧按「凑满长度」重组即可，不依赖分包字节（B）。

### 6.6 连接与初始化序列（A/B）

1. `BleUtil.connect`：检查蓝牙适配器 → 权限 → GATT 连接 → 服务发现（FFF0）→ 订阅 FFF1 通知 → MTU 协商；
2. `PcmDevice.initConnect`：先 `_setProtocolMode(unknown)`，再 `BaseDevice.initConnect`，注册连接状态监听；
3. `initializeTimeProtocol`：发送 `setTime`（时间戳握手）——成功则切新协议（`xor`），失败则回退 `legacy`；两步都失败即 `DeviceConnectionFailure.timestampTimeout`；
4. `getDeviceInfo` → `getTempSetting` → `getDeviceWorkParam` → `getAppointment` → 读杯数；
5. `readRealTimeData` 轮询 `getDeviceState`（带 `timeout` 参数），驱动温度/电量/状态/错误码。

**重试（A）**：`PcmDevice.sendHandle` 默认 `resendTimes = 3`、`timeout = 4`（秒）；写命令支持 `isClear / reSend / withCompleter`。日志关键字：`PCM connection changed before sending`、`PCM timestamp … failed`、`parse pack error: `。

### 6.7 本机实现映射（本期）

| 原型概念 | 实现位置 |
|---|---|
| 帧编解码 / XOR 变体 / 分包重组 | `services/ble/pcm-frame.ts` |
| 命令号与负载 | `services/ble/pcm-commands.ts` |
| 连接状态机、重试、协议回退、轮询 | `services/ble/pcm-link.ts` |
| HarmonyOS 蓝牙传输（扫描/GATT/CCCD/MTU） | `services/ble/harmony-ble-transport.ts` |
| 无硬件回环传输 | `services/ble/loopback-ble-transport.ts` |
| 蓝牙权限与扫描匹配 | `services/device-service.ts` + `ble-scan-match.ts` |
| WorkMode → BrewMode 转换 | `services/ble/pcm-commands.ts` 的 `toBrewMode`（仅在 `pcm-link` 下发边界调用） |
| 保存后回读校验 | `SettingVM.save()`：写温度→读 `0x15` 比对；写参数→读 `0x17` 比对 |
| 真实设备计杯 | `ControlVM` 快照监听：工作中 → 完成态计数（仅加热不计） |
| 真实设备倒计时 | `ControlVM.tickCountdownOnly()`：状态以设备为准，客户端只维护阶段与剩余 |

**本期协议依据**：参考 [CeraLib 协议](https://github.com/Just-a-lurker/CeraLib/blob/main/PROTOCOL.md)、[CeraOpenApp](https://github.com/Just-a-lurker/CeraOpenApp) 和本地 `index1.2.0.html`（309–311、335、546–548、829–841 行，不入库）。CeraLib 的 `raw/2 + 60` 仅为推测，沿用 HTML 直接读写秒数，项目保留 30 秒下限。`0x04` 时间戳握手字节保持 §6.3 原样。本期行为见 §10，待真机核验。

**连接失败（A）**：`DeviceConnectionFailure` = `bluetoothOff / notFound / timestampTimeout / disconnected / servicesUnavailable`；另有 `ConnectResultType` = `connected / notFindDevice / btNotOpen / upgradeDevice`。文案映射见 §8.3。

**固件升级（A/B）**：`UpgradeDevice` + `SendFile` + `UpgradeState`（`notStart / connectingUpgradeDeviceFailure / sendPreparing / sending / sendCompleted / sendFailure / commandException`）与 `UpgradePageState`（`deviceNeedUpgrade / deviceIsLatestVersion / deviceUpgrading / connectingUpgradeDevice / connectDeviceFailedRetry / loadingFirmwareInfo`）；固件/图片走 CDN（见 §7）。

---

## 7. 远程服务与资源（A）

| 类型 | 内容 |
|---|---|
| 后端 API | `https://service-f6h030vi-1256418151.gz.apigw.tencentcs.com/release/api`、`…/api/blade-auth`（BladeX 风格，账号/版本相关） |
| 法务文档 / 多语言站点 | `https://cdn.timeyaa.com/pmc03/cn/`、`…/en/` |
| 产品/固件资源 | `https://cdn.timeyaa.com/pmc03/PCM03S/PCM03S-…`、`…/PCM03SPRO/…`、`…/PCM03SMAX/…`（按产品线拼接固件/图片文件名，B） |
| 图片/音频素材 | `assets/images/{2x,3x,4x}/*`（74 类：电量、模式、电源、列表图标、设备图、logo、海拔图等）；`assets/audio/{bibi,bugu,didi,dingdong}.mp3` |
| 本地化 | `generated/intl/messages_{ar,en,es,ja,ko,pt,vi,zh,zh_TW}.dart` |

> **素材合规**：以上图片/音频/logo/设备图均为原 APK 资产，本期原型**不使用**，只登记名称与用途；鸿蒙工程素材全部自制（见 `AGENT.md`）。

---

## 8. 功能规格（A/B/C/D）

### 8.1 启动与主框架

- 启动 → `welcome_page`（检查新版本 `getAppLastVersion`）→ `main_page`；主页面持有设备列表与 Tab/菜单。
- 隐私弹窗：`privacyPolicyDialogTitle`「隐私协议/用户协议声明」+ 内容「应用将使用您的位置信息或蓝牙…」+「我已阅读并同意 / 拒绝并退出」；权限被拒提示 `requirePermissionsFailed`、`grantBtPermissionsRationale`、`grantLocationPermissions*`。
- 主题：`MyThemeMode` = `pcm` / `smartMug`（两种产品主题，B）；系统深浅色跟随（B）。
- 语言：9 种，`languagePage` 切换（`simplifiedChinese/english/…`、`languageAuto`）。
- 顶部/菜单文案：`mainTitle` 快乐随行、`myDevice` 我的设备、`setting` 设置、`userCenter` 用户中心、`communityTitle` 加入社群、`protocolPrivacyTitle` 隐私政策 等。

### 8.2 我的设备 / 设备列表（A）

- 区块：`currentlyConnectedDevices` 当前连接设备、`currentlyUnconnectedDevices` 当前未连接设备、`devicesNearby` 附近可连接设备、`nearbyUpgradedTip` 附近待升级设备。
- 设备卡：设备图、`deviceNameTitle` 设备名称、`connected/unconnected/connecting…` 状态、电量、`connectDevice` 连接 / `disconnectDevice` 断开 / `changeDevice` 切换设备 / `deleteDeviceTip` 删除设备。
- 操作（A，方法名）：`_scan` / `_onScanDevice`、`_connectOrDisconnectDevices`、`_connectToDevice`、`_disConnectToDevice`、`_showDialog`、`goBaseConnectPage`；扫描按钮 `reScan` 搜索设备 / `scaning` 搜索中 / `retryScan` 重新连接。
- 断开确认：`whetherDisconnect`「是否断开设备连接？」；切换确认：`whetherSwitch`「是否切换连接的设备」；删除确认：`deleteDeviceTip`「是否删除设备？」；重名：`nameIsExit`。
- 蓝牙关闭：`openBtTip`；位置开关：`location_is_closed`；扫描失败：`bleScanFailed`；未找到：`noDeviceSearched`。
- 设备命名：`deviceNameEdit` / `deviceNameEditError`（1–20 字符）/ `deviceNameTip`。

### 8.3 连接与初始化（A）

连接链路（A，`ble_util.dart` + `device_page`）：扫描 → `BleUtil.connect` → 成功 → `goBaseConnectPage`（`pop` 列表）→ `/baseConnect` → `BaseConnectPage` 可见即 `_connect()`（`showLoading("连接中")` → `connectById` → 读取设备信息 → 进入 PCM 主屏）。

失败分支与文案（A，`DeviceConnectionFailure` + l10n）：

| 枚举/原因 | 文案 key | 中文 |
|---|---|---|
| `bluetoothOff` | `openBtTip` | 手机蓝牙已关闭，请打开手机蓝牙 |
| `notFound` | `noDeviceSearched` | 未搜索到设备 |
| `timestampTimeout` | `deviceTimestampTimeout` | 等待设备确认时间戳超时 |
| `disconnected` | `deviceIsDisconnected` | 设备已经断开 |
| `servicesUnavailable` | `bleServicesUnavailable` | 无法访问设备所需的蓝牙服务或特征 |
| 其他 | `bleLinkFailed` / `bleInitFailed` / `bleNotifyFailed` / `bleMtuFailed` / `bleConnectCanceled` | 无法与设备建立蓝牙连接 / 读取设备初始设置失败 / 无法启用设备数据通知 / 蓝牙数据包大小协商失败 / 蓝牙连接已取消 |
| 通用 | `connectDeviceFailedRetry` / `deviceConnectedFailure` | 连接设备失败，请重试 / 设备连接失败 |

其他（A/B）：`deviceConnectingTip` 当前正在连接设备，请稍候...；`communicateFailed` 与设备通讯失败，将断开连接；`deviceConnectedSuccessfully` 设备连接成功；`connectDeviceErrorTip` 连接提示（蓝牙/距离/开机）。

### 8.4 PCM 控制首页（A/D）

- 组成（A 方法/文案）：状态卡（设备图、`connected/unconnected`、电量 `BatteryLevel{level, chargeState}`）、温度区（`currentTemperature`、`targetTemperature`、`presetTemperature`、`referenceValue` 参考值/海拔）、`PcmMode` 三模式、`countdownTime`、`stopTip` 紧急停止、菜单项（`personSetting` 个性设置、`reserve` 预约设置、`healthManagement` 健康管理、`productDescription` 产品说明、`moreSetTitle` 更多设置、`feedback` 意见反馈）。
- 模式按钮（A，`PcmMainScreen` 构建顺序）：`heatingExtraction` 加热萃取 → `onlyExtraction` 萃取 → `onlyHeating` 加热；选中态高亮。
- 开始确认（A 文案）：`heatingTip`「是否开始加热？」、`heatingExtractionTip`「是否开始加热&萃取？」、`onlyExtractionTip`「是否开始直接萃取？」；按钮 `startTitle` 开始 / `cancelTitle` 取消。
- 工作中：点当前模式或 `stopTip` → `deviceWorkStopTip`「设备正在制作中，是否停止？」→ `stopTitle` 停止；点其他模式 → `deviceIsWorkTip`。
- 低电量：电量低于阈值且加热类模式时 `lowBatteryHeatingWarning`「电量可能不足以完成完整加热，但仍可以热水萃取」。
- 状态机（A）：`PcmDeviceState` 7 态；`WorkMode` 与 `setWorkState` 映射（见 §3）；`isWorking` 仅 1/3/5；完成态可再次开始；停止写回 `standby`，参数保留。
- 倒计时：redux `countdownTime` 字符串；`CountdownTimeAction` 更新；空串占位（A）。
- 错误码（A）：`PcmWorkErrorCode` / `WorkErrorCode` 两套（见 §3），文案 `dryBurningTip / batteryOverheatingTip / heatingShortCircuitTip / openCircuitTip / lowBatteryHotTip / lowBatteryTip`。
- **本期（C/D）**：温度只读、单位在首页切换、缺口环配色、状态胶囊、阶段显示、磁贴入口等见 §10.3 与 `docs/design.md`。

### 8.5 PCM 个性设置页（A + C）

- 顶部 `personSetting` 个性设置；右侧 `resetSet` 恢复默认设置（确认 `resetSetTip`）。
- 卡片：`tempSetTitle` 预设加热温度（滚轮 + 预设管理 `addPreset`/`delPretempTip`/`changePresetTempTip`/`lastSelected`/`presetName`）；`referenceValue` 参考值（`altitude` 海拔高度图 `ft.png`）；`extractionPressure` 流速（`_buildSlider`，标签 `lowTitle/mediumTitle/highTitle`）；`preSoakTime` / `standstillTime` / `extractionTime` 三列滚轮；底部 `saveTitle` 保存。
- 保存流程（A）：未连接 → `notConnectDeviceTip`；`hotWatering/hotExtractioning` 跳过温度写；否则写温度并校验回读，异常 `presetTemperature not updated`；再写工作参数，异常 `deviceWorkParam not updated`；成功 `globalSuccessMessage`，失败 `globalErrorMessage`，Loading `globalWaitingTitle`。
- 恢复默认（A）：未连接/工作中拦截；确认后 `reset()` → 重读 → 滚轮回填。
- **本期（C）**：只保留萃取参数（温度/流速/三时间）+ 海拔参考表；设备信息/本地数据移入“更多设置”；温度滚轮 176、时间滚轮 144；流速三档等分（§10）。

### 8.6 预约设置（A/B）

- 页面：`pcm_reserve_page` / `reserve_page`（路由 `/pcmReserve`、`/reserve`）；方法 `_buildModeWidget`、`_buildTimeWidget`、`_buildTipTypeWidget`、`_buildVoiceWidget`、`_buildCountdownTimeWidget`、`_openOrCloseAppoint`、`_submitAppointment`。
- 字段：`DeviceAppoint{mode(turnOn/turnOff), pcmMode(hotExtraction/hotWater/onlyExtraction), hour, minute, tipMode(silent/alarm), beepIndex}`（A）。
- 文案：`reserveTitle/reserve` 预约设置、`reserveModel` 预约模式、`reserveTime` 预约时间、`alarmMode` 闹铃模式、`silentMode` 静音模式、`beepSet` 提示声设置、铃声 `bibi/bugu/didi/dingDong/coolDSound`、`startReserve` 开始预约、`endReserve` 停止预约、`closeReserveTip`「取消正在进行中的预约？」、`reserveing` 预约中、`reserveMakeTip`「后预约任务执行」、`reserveFinished`「预约任务已执行」。
- **本期（C）**：控制页磁贴进入；启用开关 + TimePicker + 模式三选一，启用开关仅进入编辑态、显式确认后生效；仅内存，触发条件见 §10.5。

### 8.7 健康管理 / 历史杯数（A + C）

- 页面：`pcm_history_page`（`/pcmHistory`、`/history`）；方法 `_startCupsPolling`、`getTimeRangeHistory`、`getTimeShow`、`onBeforeTime/onAfterTime`、`onClickBar`、`_onClearHistory`、`_onExportHistory`。
- 范围：`week` 周 / `month` 月 / `year` 年（A）；柱状图 `fl_chart`；`cupsTitle`「杯
数」、`totalCups` 总杯数、`dateTitle` 日期、`month` 月、`year` 年；空态/日期 `MM-dd`。
- 清除：`clearHistory` 清除记录 + `clearHistoryTip`「将清除此设备的所有历史杯数记录且无法恢复，是否确定？」。
- 导出：`exportHistoryHint`「可导出历史杯数记录（Excel）」、`exportHistoryAction` 导出、`exportHistoryHeader{Index,DeviceId,Date,Cups}`、`exportHistorySheetName` 历史记录、`exportHistorySuccess/Failed/Empty`、`exportHistoryShareText`。
- **本期（C）**：健康管理 = 杯数统计；周/月/年 + 周期切换 + 总杯数 + 柱状图（§10）。

### 8.8 产品说明（A/B）

- `pcm_product_description_page` / `productDescription` / `pcmProductDescription`；内容来自 CDN 或本地资源（B），入口在控制页菜单 `productDescription` 产品说明。

### 8.9 固件升级（A/B）

- 页面：`setting/device_update_page` / `device_version_page` / 路由 `/device/device_upgrade`；`UpgradeDevice` + `SendFile`。
- 文案：`firmwareUpgrade` 固件升级、`firmwareVersion` 固件版本、`hardwareVersion` 硬件版本、`currentVersion` 当前版本、`onlineVersion` 最新版本、`deviceNeedUpgrade` 此设备待升级、`deviceNeedUpgradeConfirm`、`deviceIsLatestVersion` 此设备为最新版本、`newVersionAvailable` 有新版本；升级状态 `upgradeTip/updateBackTip/upgradeFailureTip/deviceUpgrading/connectingUpgradeDevice/…LoadingFirmwareInfo`；M14 OTA 流程文案 `m14Ota*`（进入升级、擦除、传输、校验、失败恢复、保持供电）。
- 待升级设备连接：`connectingUpgradeDeviceTip`、`connectingUpgradeDeviceFailureTip`（白灯闪烁）。
- **本期（C）**：不实现 OTA；仅在更多设置展示固件版本（演示值）。

### 8.10 设置 / 设备信息（A）

- 设置页（`/setting`）：设备信息 `deviceInfo`（型号 `deviceModel`、`deviceNameTitle`、`firmwareVersion`、`hardwareVersion`、`manufacturerName` 厂家名称、`msTitle` Mac 地址）、`versionInformation` 版本信息、`firmwareUpgrade` 固件升级、`language` 语言、`protocolPrivacyStatement` 隐私声明、`protocolUserAgreement` 用户协议。
- 设备名称修改：`deviceNameEdit` / 提示 / 1–20 字校验 / 重名 `nameIsExit`。
- **本期（C）**：更多设置页展示设备名称、固件版本、硬件型号、本地数据；无 OTA/语言/主题。

### 8.11 用户中心 / 账号（A，本期不做）

- 页面：`user_center_page`、`mine_login_page`、`mine_registe_page`、`change_password_page`、`forgetPassword`；文案：`loginTitle` 用户登录、`signUp` 用户注册、`userEmail/userPassword`、`currentPassword/newPassword`、`forgetTitle/forgetButtonTitle`、`loginout/loginoutTip`、`loginFailed/registrationFailedTip/psChangeFail/reLoginTip`、`registeGetSmsCode*` 验证码、`privacyPolicy`。
- 账号数据与设备归属通过 `account` 字段写入本地库（A）。

### 8.12 反馈 / 邮件 / 社群（A，本期不做）

- `feedback_page`：`feedbackContent`、`feedbackContentTip`（3 个工作日内联系）、`feedbackContentSuccess`、`feedbackContentEmptyTip`、`feedbackContentBackTip`（放弃反馈确认）。
- `email_page` / `sendEmail`：`emailFirstTip/SecondTip`、`copyEmail`、`emailErrorText`；`flutter_email_sender` 插件。
- `communityTitle/communityTip`：微信扫码加入社群。
- `helpAndFeedback` / `helpAndFeedbackTitle` 帮助与反馈。

### 8.13 通用交互（A）

- 弹窗文案：`confirmTitle` 确认、`cancelTitle` 取消、`globalAlertOkButtonTitle` 好的、`rejectTitle` 拒绝并退出、`globalConfirmationMessage`。
- Loading：`loadingTitle` 加载中、`globalWaitingTitle` 请稍侯...、`deviceConnectingTip`。
- Toast：`globalSuccessMessage`、`globalErrorMessage`、`copyTip` 复制成功、`notSupport` 抱歉，此设备暂不支持此功能。
- 权限：`permissionsTip`、`grantLocationPermissions*`、`requirePermissionsFailed`、`grantBtPermissionsRationale`。
- 版本：`newVersionAvailable`、`deviceIsLatestVersion`、`loadingFirmwareInfo`。

---

## 9. 业务规则（A，按调用整理）

1. **扫描**：手动触发；扫描中 `is scaning...`；忽略无 productId/不支持的广播（`BLE scan ignored/parse failed`）；按 productId 分类为 PCM/M14/M14Pro/升级设备。
2. **连接**：连接前检查蓝牙适配器与权限；失败按 `DeviceConnectionFailure` 分支提示并 `disConnectById`；成功后读设备信息、订阅通知、协商 MTU。
3. **协议回退**：`PcmProtocolMode` 先试新协议，失败回退 legacy/xor（B）；命令重发 3 次、超时 4s。
4. **温度**：模型以华氏存储；显示按 `TemperatureUnit` 换算；工作态拒绝改温；保存后回读校验。
5. **工作参数**：写入后回读校验；失败 `deviceWorkParam not updated`。
6. **停止**：按状态反推模式（`hotWatering→hotWater`、`coldExtractioning→extraction`、其余→hotExtraction），写 `standby`，不 `reset`。
7. **预约**：设备侧 `DeviceAppoint`（模式/时间/提示方式/铃声）；本地倒计时与“预约中/已执行”；取消需确认。
8. **历史/健康**：按 `cups` 表聚合周/月/年；清除需确认；导出 Excel 行 = 序号/设备 ID/日期/杯数。
9. **升级**：检测版本 → 下载固件 → 进入升级模式 → 擦除/传输/校验 → 重连确认；失败可恢复；升级中禁止退出（确认 `updateBackTip`）。
10. **持久化**：设备/预设/杯数入库；语言/主题偏好；连接态不持久化。
11. **日志**：BLE 扫描/连接/断开、升级流程均有 tag 日志（`BLE scan raw/parsed`、`PCM disconnect failed`、`new Device:` 等）。

---

## 10. 本期原型规格（C/D）

> 本节是鸿蒙原型**实际要实现的行为**；与上面逆向事实不同处，均已按用户确认或截图对齐。

### 10.1 范围

- 做：设备列表（添加/搜索/连接/断开）、连接/初始化过渡、PCM 控制首页、个性设置（萃取参数）、预约设置、健康管理（杯数统计）、本地持久化与清除。
- 做：**真实 BLE 接入**（扫描/连接/GATT/协议编解码/重试/协议回退），见 §6.7。
- 不做：OTA、账号/登录/注册、反馈/邮件/社群、多语言、产品说明在线阅读、主题切换、历史导出 Excel（用本地统计替代）、M14/M14Pro 设备。

### 10.2 设备与连接（C）

- **扫描**：仅手动触发（进页/回前台不自动）；单轮固定 **12 秒**，到期自动结束；同一时间仅一轮，新轮先取消旧轮。关闭搜索页/卡片、替换扫描、进入后台、页面/Ability 销毁、发起连接前立即取消：注销监听、停止扫描、清定时器、使该轮失效；不后台续扫、回前台不恢复。
- **轮次隔离**：每轮持独立标识；旧权限结果、旧超时、旧广播回调须校验轮次与活动状态，不得写入/改动/停止新一轮或触发页面更新；取消后的异步授权结果丢弃。
- **状态**：`ScanStatus` 区分 `OK=0 / NOT_SUPPORTED=1 / BLUETOOTH_OFF=2 / PERMISSION_DENIED=3 / START_FAILED=4`，另有内部 `CANCELED=5`（取消不报错、不弹错误提示）。无能力不申请权限；权限拒绝不得误报蓝牙关；四类失败分别提示。
- **匹配与合并**：同一轮按**非空 ID** 合并多次广播（保留最强证据与名称），空 ID 不合并、不可连接。强匹配 = 名称（广播名/本地名以 `BL_PCM03`/`PCM03`/`M14PRO`/`M14` 开头，大小写不敏感）或厂商特征（`0xFFFF` + 6 字节负载 + 可连接 + 工厂名/空名）；结果**同时列出全部名称与厂商设备，仅排序上名称优先于厂商**；仅当无任何强匹配时才回退列出仅带 `FFF0` 服务的设备。已添加设备按 id 去重，始终保留添加入口。
- 列表 → 连接过渡 → 控制首页；成功后清栈不回列表；失败可重试/返回列表并保留卡片。
- **连接**：连接前取消扫描；只用所选非空 ID（重连沿用上次成功 ID），禁重扫/同名换机。GATT 发现后经 `FFF0` 服务、`FFF1` 通知/CCCD、`FFF2` 写入；MTU 协商失败回退默认 MTU 继续；完成 `0x04` 握手并收到本次会话新鲜 `0x00` 快照才算成功。仅底层连接/ACK/缓存/旧会话回包无效。
- 主动断开需确认并回列表；初始化失败/超时/取消/断连清理请求、轮询、定时器、监听与 GATT，标记未连接并丢弃旧回包；意外断连冻结读数，重连按新会话快照恢复。

### 10.3 控制首页（C/D）

- 只读缺口环（270°，底部缺口），弧长=当前温度/100℃，颜色绿 <60℃ / 黄 60–85℃ / 红 ≥85℃；小圆点标预设温度。
- 预设温度大字显示；运行中显示阶段（加热中/预浸泡中/停顿中/萃取中）与剩余时长；单位胶囊 ℉/℃ 切换并持久化。
- 模式：加热萃取 / 萃取 / 加热；开始需确认；工作中点当前模式或紧急停止（悬浮危险栏）→ 停止确认；点其他模式仅提示；低电量提示。
- `0x02 [BrewMode, 开关]`（模式见 §6.3）。启动发 `1`，超时也不自动重发。停止抢占普通请求及重试，用本次启动的同一模式发 `0`，不得补发被抢占的启动。启停均以命令后新鲜 `0x00` 确认对应工作态或待机，单凭 ACK 不报成功。
- 磁贴两行两列：个性设置、预约设置、健康管理、更多设置；预约确认生效后显示“已预约 HH:mm · 模式”。
- **阶段与倒计时**：加热到预设 → 预浸泡 → 停顿 → 萃取 → 完成；加热段**不计入**萃取类倒计时（仅加热模式计入）；以设备状态为准。
- **温度不在控制页设置**：只在个性设置滚轮修改（保存时回读校验）。

### 10.4 个性设置（C）

- 温度及三项时间用滚轮，流速滑杆低/中/高三等分、右侧显示档位。底部保存前按 §10.10 校验，越界或不符合步进拒绝下发，禁止截断或回绕。
- `0x16` 写华氏温度，核对回显后读 `0x15` 的预设值。`0x18` 写 4 字节 `[流速, 预浸, 停顿, 萃取]`，读 `0x17` 的 12 字节负载，依次取零基偏移 `[0,1,4,7]`。全部与写入值一致才成功，超时、空包、长度错误或值不符均失败。
- 海拔参考表（参考数据）：0/1640/3281/4921/6561/8202/9842 m → 参考上限 ℃/℉；说明“海拔越高，沸点越低”。
- 恢复默认在标题栏，工作态全部控件禁用；未连接保存提示后返回；保存失败保留草稿可重试。
- 恢复默认确认后实际仅下发 `0x20`（6 字节 0）与 `0x23`（2 字节 0），随后读 `0x15`/`0x17`，仅在回读有效时采用设备实际值；APK 历史逆向的 `0x02`/`0x19` 不在本期序列内。该序列待真机核验。

### 10.5 预约设置（C）

- 控制页磁贴进入；启用开关 + 24h 时间 + 模式三选一，控制页显示摘要。启用开关仅进入编辑态，显式确认后预约才生效，仅在内存绑定当前设备 ID 和下一次该时刻的具体本地日期。
- 到点仅原设备已连接且空闲时尝试启动一次，随即关闭。错过或失败不补发、不跨日重复。断连、切换设备或清除本地设置立即取消，重连不恢复。

### 10.6 健康管理（C）

- 周/月/年 + 周期切换（未来不可选）；总杯数 + 累计；柱状图（周 7 天 / 月 30/31 天 / 年 12 个月）。
- 设备确认「加热萃取」或「萃取」从工作态自然进入完成态才计 1 杯，重复快照不累加。仅加热、启动失败、手动停止、断连均不计，存入 `stats.cups`。
- 杯数索引：`stats.cups` 按内容版本解析一次并建立日期索引，周/月/年与周期切换复用，避免逐桶重复拆分；日期桶按本地自然日（`YYYY-MM-DD`）计算，跨月/闰年与夏令时不影响归属。

### 10.7 更多设置（C）

- 设备信息（名称/固件版本/硬件型号）、本地数据（清除本地设置二次确认；清除已添加设备、预约和杯数，不影响豆仓与咖啡记录）。

### 10.8 豆仓与记录（C/D）

- 豆子熟成：每支豆子可单独设置养豆 0–120 天、赏味 1–365 天（默认 14 / 30）；阶段与时间条仍按烘焙日期 + 存放状态倍率（0.1 / 1.0 / 1.2）计算，天数按自然日计算。
- 豆子剩余：规格卡填写整包克数与累计已减少克数，剩余 = 整包 − 已减少；详情更多菜单「减少克数」做单次扣减；咖啡记录扣减/删除退回都作用在同一 `remainGrams` 上。用量/金额展示最多 6 位小数、回填不截断；库存扣减/退回按 1e-6 精度运算；不承诺对旧金额做存储舍入。
- 豆子萃取参数：新增「萃取参数」分组，记录豆重（g）、液重（g）、萃取时间（s）、水温（℃）、磨粉粗细（磨豆机刻度，无单位）、流速；全部选填，0 表示未记录；编码追加在 `Bean` 尾部，旧数据按 0 兼容。
- 咖啡记录：关联豆子时显示「使用豆量」，优先取该豆萃取参数中的豆重，未设置时默认 18g；可改，保存按该克数扣减，超出剩余或 ≤0 时拦截；删除记录按同一克数退回。容量以原始 ml 为唯一存储值，ml/oz 仅换算显示；未手改容量数字时切换单位不改原 ml，手改后才按 `29.5735` 换算。
- 咖啡记录照片贴纸：编辑页可选相册照片，选图后异步复制到沙箱（临时文件完成后改名，失败/取消不留半成品），读取元数据后按最长边 2048 请求解码（`desiredSize`，原图更小不放大），串行调用 CoreVisionKit 主体分割抠成透明 PNG（`coffee_<id>_cut_*.png`，存沙箱）；咖啡贴纸在 alpha 外围烘焙白色描边（TaskPool 计算，豆子抠图不加），主体大小 60%–140%；分割不支持/失败/无主体回退原图并提示，描边失败保留无描边前景（不承诺提示）；贴纸显示在记录行左侧替代杯子图标，并叠加到月历对应日期格（取当天最晚一条有图记录）；成功提交后仅删除不再被任何豆子或记录引用的旧图。
- 记录日历与索引：记录页按数据版本一次性解码并建立日期索引（日期→记录、摄入合计、首末杯、最新贴纸）；月历日期标记、切日期、全月/今天列表复用索引，同版本不重复全量解码，排序不得原地修改缓存数组。
- 自然日与 DST：`BeanRules` 日期解析拒绝非法公历日期（如 `2025-02-30` 不归一）；自然日差、周/月/年桶与熟成天数按本地年月日或 UTC 日序计算，不受夏令时 23/25 小时日影响；旧库日期存储兼容不变。
- 豆仓刷新：只保留单一数据变化信号，数据内容未变不重复解码/排序/重建；保存/删除后展示最新内容且不残留旧卡片。
- 记录编辑：记录详情提供「编辑记录」，同页预填日期/时间/饮品/品类/容量/摄入/关联豆/豆量/花费/评分/备注/模板；同豆编辑按新旧豆量差额调整库存，换豆先退旧豆再扣新豆，取消不改变库存。
- 海拔：豆子编辑的「海拔」是文本输入，支持 `1900` 与 `1200~1900` 范围写法。
- 旧豆子/旧记录字段不变，`restDays` / `peakDays` / `doseGrams` 沿用既有编码位置，不新增字段序号。
- 咖啡记录编码追加第 19/20 字段（`imageUri` / `imageScale`）；18 字段旧记录按无贴纸、100% 解码。
- 性能真机待验证：12/48MP 大图分割与描边内存/耗时、千条咖啡记录日历索引、杯数统计索引、百张豆卡刷新与滚动；未验证前不得宣称通过。

### 10.9 持久化与清除（C）

| 数据 | 重启 |
|---|---|
| 温度单位、工作参数、已添加设备列表 | 保留 |
| 杯数统计 | 保留 |
| 连接态 / 运行态 / 预约 | 不保留 |
| 清除本地设置 | 二次确认 → 清除已添加设备、预约、杯数与本地参数/偏好 → 断开 → 回未扫描列表；不影响豆仓与咖啡记录 |

第二阶段豆仓+咖啡记录持久化（真机待验证）：

- 采用 `filesDir/library-v1.json` 单文件版本 1，`beans` / `logs` 沿用原编码与尾部追加兼容。
- 写入使用同目录临时文件：完整写入并同步、校验通过后 rename 替换正式文件；任一步失败保留原正式文件。
- 仅当正式文件不存在时读取旧偏好库 `happyrun_beans` 的两个键（`beans.list` / `logs.list`）；首次有效变更保存后切换到正式文件，旧库保留。正式文件损坏或读取失败时阻止写入并可重试，不得静默回退或覆盖；旧版本降级不可读新变更。
- 变更串行执行；保存成功后发布状态并回收无引用图片；编辑草稿退出时清理，保存失败保留；清除本地设置不影响此数据。
- 第二阶段验收（真机待验证）：冷启动正确读取/迁移旧库；旧编码字段保持可读；小数库存读写一致；换豆保存失败不误扣库存；换图成功后回收旧图、取消或退出清理草稿；取消编辑不改数据与库存；重启后数据与图片引用一致。

### 10.10 参数范围与默认值（UI 约束）

| 项 | 值 |
|---|---|
| 温度 | 100–204℉，℃ 按显示单位换算，默认 60℃ |
| 预浸泡 / 停顿 | 各 0–10s，默认 0，步进 1 |
| 萃取时间 | 30–250s，步进 10，默认 30 |
| 流速 | 1–15，步进 1，默认 8（中位） |
| 运行 tick | 1000ms，电量取设备快照 |
| 低电量阈值 | 18% |
| 杯数 | 完成萃取类 +1 |
| 豆子熟成 | 养豆 0–120 天（默认 14）、赏味 1–365 天（默认 30） |
| 咖啡记录 | 使用豆量默认取豆子萃取参数豆重，未设置时 18g；关联豆子时按填写值扣减 |
| 豆子萃取参数 | 六项均选填、非负；0/空表示未记录（豆重/液重 g、萃取时间 s、水温 ℃、磨粉粗细无单位、流速按使用习惯填写） |

### 10.11 日志与隐私（C）

- 全环境（debug/release/测试/hilog/console/错误路径）统一脱敏，不得以调试开关例外。
- 禁止输出：设备 ID/MAC/地址、广播/本地/展示/工厂名、广播与扫描响应内容（AD 字节、服务/厂商 ID 与负载、名称、RSSI 等）、GATT 收发帧/字节/负载、异常文本（`message`/`stack`/`JSON.stringify`）、系统错误描述、用户输入。
- 仅允许固定事件/状态常量、计数与数值码（`ScanStatus`、连接/平台/GATT/协议码、重试与收发计数）；收发只记计数。日志经固定出口（BLE 用 `HappyRunBle`），调用方不拼接任意文本。
- 第 6 节/附录 E 的历史逆向日志仅作证据，不代表本期格式。

---

## 11. 与 APK 的差异与裁剪（C）

| 差异 | APK 行为 | 原型行为 | 级别 |
|---|---|---|---|
| 连接落地页 | `BaseConnectPage` 直接挂载 `PcmPage`，可见即连 | 独立过渡页（连接中→初始化中），成功进入控制页 | C |
| 控制页温度 | 圆环拖动/预设管理，抬手提交 | 只读指示，温度只在个性设置修改 | C（2026-12-03 截图对齐 + 用户确认） |
| 单位切换 | 设置页未见单位控件 | 控制页圆环下方切换 ℃/℉，立即持久化 | C |
| 温度预设管理 | 多预设（命名/新增/删除/切换） | 只保留单一预设温度 | C |
| 控制页布局 | Flutter 卡片 + 设备图 + 六宫格 | 无设备图的缺口环 + 四磁贴（个性/预约/健康/更多） | D |
| 预约 | 设备侧预约（模式/提示方式/铃声） | 本地单次预约，绑定设备和日期（§10.5） | C |
| 健康管理 | 历史杯数 + 图表 + Excel 导出 | 杯数统计（周/月/年 + 周期切换），无导出 | C |
| 产品说明 | CDN/在线页面 | 不实现 | C |
| 升级/OTA | 完整固件升级链路 | 不实现，仅展示固件版本 | C |
| 账号/反馈/社群/语言/主题 | 完整实现 | 不实现（仅简体中文、跟随系统） | C |
| 设备形态 | PCM03/M14/M14Pro/智能杯 | PCM03S-MAX（真实 BLE） | C |
| 权限 | 蓝牙/定位/存储权限 | 只申请 `ohos.permission.ACCESS_BLUETOOTH`（首次扫描/连接时） | C |
| 温度调节范围 | `DeviceMaxMinValue` 100–208℉，滚轮按原始华氏值对齐 100…208 | 100–204℉，按显示单位换算 | C（R5） |
| 萃取时间上限 | AOT 默认 60–360s | 30–250s，10s 步进，直接读写秒数 | C（R5） |
| 蓝牙命令负载 | 全量命令（含 M14 系列、OTA） | 只实现 PCM03S 的设备状态/温度/工作参数/工作状态/时间/杯数子集，其余命令保留命令号但标 B | C（R5） |
| 真实 BLE 验证 | 真机量产验证 | 协议层用回环传输自测；真实设备路径需真机手测 | — |

---

## 12. 验收要点（本期）

1. 列表 → 加号 → 搜索页 → 添加 → 列表展示；已添加设备可多台且保留添加行；长按卡片可删除（确认后持久化）。
2. 连接过渡两段式；失败可重试/返回；成功后控制页，列表不回退。
3. 控制页：缺口环/预设/阶段/倒计时/电量/模式/磁贴正确；温度只读；单位切换与持久化。
4. 运行：加热到预设→预浸泡→停顿→萃取→完成；加热不计入萃取倒计时；停止/断连/重连符合规则。
5. 个性设置：滚轮/滑杆/海拔表；保存成功留页、失败保留草稿；恢复默认符合 §10.4（本期序列待真机核验）；工作中锁定。
6. 预约：控制页摘要、启用开关显式确认后生效、指定设备单次触发和取消符合 §10.5。
7. 健康：周/月/年 + 周期切换；总杯数 = 图表合计；计数规则正确；持久化。
8. 更多设置：设备信息/本地数据/清除本地设置（二次确认；清除已添加设备、预约和杯数，不影响豆仓与咖啡记录）。
9. 参数范围、步进与默认值符合 §10.10，拒绝非法写入，逐项校验回读（§10.4）。
10. BLE：首次扫描/连接申请 `ACCESS_BLUETOOTH`，拒绝后提示并允许重试；协议层回环用例（帧往返/校验和/分包/两帧粘包/重同步/XOR）全部通过。
11. 无 APK 素材；无网络请求；深色模式与 1.3 倍字体可用。
12. 扫描：仅手动、固定 12 秒；关闭/替换/后台/销毁/连接前取消，旧授权/旧超时/旧回调不影响新一轮；四类失败区分，内部 `CANCELED` 不报错；同非空 ID 合并；名称与厂商强匹配同时列出、仅排序名称优先，FFF0 仅无强匹配回退；连接只用所选 ID，经 `FFF0`/`FFF1` 通知/`FFF2` 写入、MTU 失败回退、GATT 握手与本次新鲜 `0x00` 确认。
13. 日志：全环境不输出设备 ID/名、广播/收发内容与异常文本，仅固定事件/计数/数值码。
14. CI/发布门禁与真机、远程 CI 验证状态见 `AGENT.md` 与 `docs/release.md`；未实跑验证前不得宣称通过。

---

## 附录 A：简体中文文案全表（A，302 条，来自 `messages_zh.dart`）

> 原样提取；表格中的 `<br>` 表示原文换行。键名为 Flutter 本地化 key。

| key | 中文 |
|---|---|
| `addPreset` | 添加预设 |
| `agreeTitle` | 接受 |
| `alarmMode` | 闹铃模式 |
| `altitude` | 海拔高度 |
| `and` | 和 |
| `appTitle` | 快乐随行 |
| `batteryOverheating` | 电池过热，代码：02。请稍候再操作 |
| `beepSet` | 提示声设置 |
| `bibi` | 哔哔声 |
| `bleConnectCanceled` | 蓝牙连接已取消 |
| `bleInitFailed` | 读取设备初始设置失败 |
| `bleLinkFailed` | 无法与设备建立蓝牙连接 |
| `bleMtuFailed` | 蓝牙数据包大小协商失败 |
| `bleNotifyFailed` | 无法启用设备数据通知 |
| `bleScanFailed` | 无法启动蓝牙扫描 |
| `bleServicesUnavailable` | 无法访问设备所需的蓝牙服务或特征 |
| `bugu` | 布谷声 |
| `cancelTitle` | 取消 |
| `changeDevice` | 切换设备 |
| `changePresetTempTip` | 是否修改预设温度值？ |
| `clearHistory` | 清除记录 |
| `clearHistoryTip` | 将清除此设备的所有历史杯数记录且无法恢复，是否确定？ |
| `clickHere` | 点此查看 |
| `closeReserveTip` | 取消正在进行中的预约？ |
| `commandException` | 设备升级时指令异常 |
| `communicateFailed` | 与设备通讯失败，将断开连接 |
| `communityTip` | 请使用微信扫码并关注 |
| `communityTitle` | 加入社群 |
| `confirmTitle` | 确认 |
| `connectDevice` | 连接设备 |
| `connectDeviceErrorTip` | 连接过程中，请确保：<br>1，手机蓝牙打开；<br>2，设备与手机的距离小于5米；<br>3，设备已正常开机。 |
| `connectDeviceFailedRetry` | 连接设备失败，请重试 |
| `connected` | 已连接 |
| `connecting` | 连接中... |
| `connectingUpgradeDeviceFailureTip` | 连接待升级设备失败，请确认其处于待升级状态（白灯闪烁） |
| `connectingUpgradeDeviceTip` | 正在连接待升级设备 |
| `contactInformation` | 联系方式 |
| `contactInformationTip` | 请输入您的联系方式，如邮箱 |
| `coolDSound` | 炫酷声 |
| `coolingDown` | 降温中 |
| `copyEmail` | 复制邮箱地址 |
| `copyTip` | 复制成功 |
| `cups` | 杯 |
| `cupsTitle` | 杯<br>数 |
| `currentPassword` | 当前密码 |
| `currentStatus` | 当前状态 |
| `currentTemperature` | 当前温度 |
| `currentVersion` | 当前版本 |
| `currentlyConnectedDevices` | 当前连接设备 |
| `currentlyUnconnectedDevices` | 当前未连接设备 |
| `dateTitle` | 日期 |
| `delPretempErrorTip` | 温度预设至少保留一个 |
| `delPretempTip` | 确认删除温度预设？ |
| `deleteDeviceTip` | 是否删除设备？ |
| `deviceConnectedFailure` | 设备连接失败 |
| `deviceConnectedSuccessfully` | 设备连接成功 |
| `deviceConnectingTip` | 当前正在连接设备，请稍候... |
| `deviceConnection` | 设备连接 |
| `deviceConnectionTimeout` | 连接设备超时 |
| `deviceDisconnectFailure` | 设备断开失败 |
| `deviceError` | 设备出现故障，代码：03，请联系客服电话处理:4008116368 |
| `deviceInfo` | 设备信息 |
| `deviceIsDisconnected` | 设备已经断开 |
| `deviceIsLatestVersion` | 此设备为最新版本 |
| `deviceIsWorkTip` | 设备正在制作中，请稍候再试 |
| `deviceModel` | 设备型号 |
| `deviceName` | CERT+智能杯 |
| `deviceNameEdit` | 设备名称修改 |
| `deviceNameEditError` | 设备名称长度为1-20个字符 |
| `deviceNameTip` | 请输入设备名称 |
| `deviceNameTitle` | 设备名称 |
| `deviceNeedUpgrade` | 此设备待升级 |
| `deviceNeedUpgradeConfirm` | 此设备待升级，是否立即升级？ |
| `deviceOff` | 设备关机 |
| `deviceOn` | 设备开机 |
| `deviceSetTitle` | 设备设置 |
| `deviceSetUnitCelsiusTitle` | 摄氏度(℃) |
| `deviceSetUnitFahrenheitTitle` | 华氏度(℉) |
| `deviceTimestampTimeout` | 等待设备确认时间戳超时 |
| `deviceUpgrading` | 设备升级中 |
| `deviceWorkStopTip` | 设备正在制作中，是否停止？ |
| `devicesNearby` | 附近可连接设备 |
| `didi` | 滴滴声 |
| `dingDong` | 叮咚声 |
| `disconnectDevice` | 断开 |
| `doubleClickTip` | 双击可进行编辑 |
| `downloadFileFailureTip` | 下载文件失败，请稍候再试 |
| `downloadFileTip` | 正在下载文件 |
| `dryBurningTip` | 设备处于干烧状态，代码：01。 |
| `emailErrorText` | 请输入正确的邮箱号 |
| `emailFirstTip` | 如果您需要帮助，请随时和我们联系，我们尽快提供满意的服务。 |
| `emailSecondTip` | 感谢您对我们产品的信任和支持。 |
| `endReserve` | 停止预约 |
| `english` | 英文(English) |
| `exitTip` | 再按一次退出应用 |
| `exportHistoryAction` | 导出 |
| `exportHistoryEmpty` | 暂无可导出的历史记录 |
| `exportHistoryFailed` | 导出失败，请稍后重试 |
| `exportHistoryHeaderCups` | 杯数 |
| `exportHistoryHeaderDate` | 日期 |
| `exportHistoryHeaderDeviceId` | 设备ID |
| `exportHistoryHeaderIndex` | 序号 |
| `exportHistoryHint` | 可导出历史杯数记录（Excel） |
| `exportHistoryShareText` | 历史杯数记录 |
| `exportHistorySheetName` | 历史记录 |
| `exportHistorySuccess` | 导出文件已生成 |
| `extractionPressure` | 流速 |
| `extractionTime` | 萃取时间<br>(S) |
| `feedback` | 意见反馈 |
| `feedbackContent` | 反馈内容 |
| `feedbackContentBackTip` | 您已经填写了反馈内容，确认放弃反馈？ |
| `feedbackContentEmptyTip` | 请填写反馈内容 |
| `feedbackContentSuccess` | 提交成功，感谢您的反馈 |
| `feedbackContentTip` | 感谢您的反馈，香之君会在3个工作日内联系您。 |
| `firmwareUpgrade` | 固件升级 |
| `firmwareVersion` | 固件版本 |
| `forgetButtonTitle` | 提交 |
| `forgetResetErrorAlertLabel` | 抱歉，重置失败。如果你还没有注册，请先注册。 |
| `forgetTitle` | 忘记密码 |
| `friday` | 周五 |
| `globalAlertCancelButtonTitle` | 取消 |
| `globalAlertOkButtonTitle` | 好的 |
| `globalConfirmationMessage` | 您确定要这样做吗? |
| `globalCountryNameBR` | BR |
| `globalCountryNameCAN` | CAN |
| `globalCountryNameChina` | CN |
| `globalCountryNameDE` | DE |
| `globalCountryNameFR` | FR |
| `globalCountryNameJP` | JP |
| `globalCountryNameKR` | KR |
| `globalCountryNameKY` | Cayman Is. |
| `globalCountryNameUSA` | USA |
| `globalDeviceConnectedStateTitle` | 已连接 |
| `globalDeviceConnectingStateTitle` | 连接中 |
| `globalDeviceDisconnectedStateTitle` | 未连接 |
| `globalDeviceDisconnectingStateTitle` | 断开中 |
| `globalDisconnectDevice` | 断开设备 |
| `globalErrorMessage` | 很抱歉，操作失败，请重试 |
| `globalLocalStringKey` | en_ZH |
| `globalNoDeviceMessage` | 请先连接您的设备 |
| `globalPleaseLoginMessage` | 请先登录 |
| `globalSuccessMessage` | 操作成功 |
| `globalUnKnowMessage` | 未知 |
| `globalWaitingTitle` | 请稍侯... |
| `grantBtPermissionsRationale` | 请授予蓝牙权限,如果没有所请求的权限，应用将无法搜索到设备，请打开应用设置界面，修改应用权限。 |
| `grantLocationPermissions` | 请授予位置权限 |
| `grantLocationPermissionsRationale` | 请授予位置和发现附近设备权限,如果没有所请求的权限，应用将无法搜索到设备，请打开应用设置界面，修改应用权限。 |
| `hardwareVersion` | 硬件版本 |
| `healthManagement` | 健康管理 |
| `heatComplete` | 加热完成 |
| `heating` | 加热中 |
| `heatingExtraction` | 加热萃取 |
| `heatingExtractionTip` | 是否开始加热&萃取？ |
| `heatingExtractioning` | 加热萃取中 |
| `heatingShortCircuitTip` | 设备出现故障，代码：02，请联系客服电话处理:4008116368 |
| `heatingTip` | 是否开始加热？ |
| `helpAndFeedback` | 帮助与反馈 |
| `helpAndFeedbackTitle` | 帮助与反馈 |
| `highTitle` | 高 |
| `insulating` | 保温中 |
| `isConnecting` | 正在连接... |
| `keepWarmComplete` | 保温完成 |
| `keepingWarm` | 保温中 |
| `language` | 语言(Language) |
| `languageAuto` | 自动,跟随系统(Auto) |
| `lastSelected` | 上次使用 |
| `leaveMessage` | 留言 |
| `leaveMessageTip` | 或给我们留言 |
| `loadingFirmwareInfo` | 加载固件信息中 |
| `loadingTitle` | 加载中 |
| `location_is_closed` | 手机的位置信息开关可能未打开，如未打开位置信息开关将搜索不到设备 |
| `loginFailed` | 登录失败 |
| `loginPasswordErrorText` | 请输入密码，6-18位 |
| `loginPasswordLabelTitle` | 密码 |
| `loginTitle` | 用户登录 |
| `loginout` | 退出登录 |
| `loginoutTip` | 确认退出登录？ |
| `logoTitle` | 香之君 |
| `lowBatteryHeatingWarning` | 电量可能不足以完成完整加热，但仍可以热水萃取 |
| `lowBatteryHotTip` | 设备电量低，请尽快充电，代码：04 |
| `lowBatteryTip` | 设备电量低，请尽快充电，代码：05 |
| `lowTitle` | 低 |
| `m14BatteryLed` | 电量灯 |
| `m14Brightness` | 灯亮度等级 |
| `m14OtaBusy` | 正在升级，请稍候。 |
| `m14OtaConfirming` | 正在重连确认版本 |
| `m14OtaEntering` | 正在进入升级模式 |
| `m14OtaErasing` | 正在准备设备 |
| `m14OtaFailed` | 升级失败或结果未确认，请重试恢复设备。 |
| `m14OtaKeepPower` | 升级完成前请保持设备供电，手机不要远离设备。 |
| `m14OtaRecovery` | 存在未完成的升级，可返回此页面重试恢复。 |
| `m14OtaSending` | 正在传输固件 |
| `m14OtaVerifying` | 正在校验固件 |
| `m14PartialSave` | 部分设置已保存，其余设置未确认。 |
| `m14Power` | 功率档位 |
| `m14ReadFailed` | 读取设置失败，请重新连接或刷新重试。 |
| `m14Refresh` | 刷新 |
| `m14SaveFailed` | 设置未确认，请重新连接后重试。 |
| `mainTitle` | 快乐随行 |
| `manufacturerName` | 厂家名称 |
| `markingTip` | 设备正在制作中，请稍候再试 |
| `mediumTitle` | 中 |
| `monday` | 周一 |
| `month` | 月 |
| `moreSetTitle` | 更多设置 |
| `msTitle` | Mac地址 |
| `myDevice` | 我的设备 |
| `myDeviceTitle` | 我的设备 |
| `nameIsExit` | 该名称已被其他设备占用 |
| `nearbyUpgradedTip` | 附近待升级设备 |
| `newPassword` | 新密码 |
| `newVersionAvailable` | 有新版本 |
| `noDeviceSearched` | 未搜索到设备 |
| `notConnect` | 未连接 |
| `notConnectDeviceTip` | 当前未连接设备，请先连接设备再操作 |
| `notGetProjectNumberTip` | 未获取到设备的项目编号，请退出升级页面再试试 |
| `notSupport` | 抱歉，此设备暂不支持此功能 |
| `onlineVersion` | 最新版本 |
| `onlyExtraction` | 萃取 |
| `onlyExtractionTip` | 是否开始直接萃取？ |
| `onlyExtractioning` | 萃取中 |
| `onlyHeating` | 加热 |
| `onlyHeatingUp` | 加热中 |
| `openBtTip` | 手机蓝牙已关闭，请打开手机蓝牙 |
| `openCircuitTip` | 设备出现故障，代码：03，请联系客服电话处理:4008116368 |
| `passwordChange` | 密码修改 |
| `permissionsTip` | 为使用蓝牙搜索附近设备，请授予位置权限和相关蓝牙权限 |
| `personSetting` | 个性设置 |
| `policyTip` | 我已阅读并同意 |
| `policyTitle` | 隐私政策 |
| `preSoakTime` | 预浸泡时间<br>(S) |
| `presetName` | 预设名称 |
| `presetNameTip` | 请输入预设名称 |
| `presetNameTooLong` | 预设名称过长，请不要超过20个字符 |
| `presetTemperature` | 预设温度 |
| `privacyPolicyDialogContent` | 应用将使用您的位置信息或蓝牙，以便发现和连接蓝牙设备。具体详情请您仔细阅读隐私协议和用户协议，点击 |
| `privacyPolicyDialogTitle` | 隐私协议/用户协议声明 |
| `productDescription` | 产品说明 |
| `protocolPrivacyStatement` | 香之君隐私声明 |
| `protocolPrivacyTitle` | 隐私政策 |
| `protocolUserAgreement` | 香之君用户协议 |
| `psChangeFail` | 修改密码失败 |
| `reLoginTip` | 密码修改成功，请重新登录 |
| `reScan` | 搜索设备 |
| `referenceValue` | 参考值 |
| `registeButtonTitle` | 注册 |
| `registeErrorAlertLabel` | 抱歉，注册失败。如果您已经注册，请直接登录。 |
| `registeGetSmsCodeAlertLabel` | 验证码 |
| `registeGetSmsCodeButtonTitle` | 获取验证码 |
| `registeSmsCodeLabel` | 验证码 |
| `registrationFailedTip` | 注册失败，邮箱可能已被注册 |
| `rejectTitle` | 拒绝并退出 |
| `requirePermissionsFailed` | 需要开启位置/蓝牙权限才能为您连接蓝牙设备，请前往【设置】-【应用权限】中手动开启 |
| `reserve` | 预约设置 |
| `reserveFinished` | 预约任务已执行 |
| `reserveMakeTip` | 后预约任务执行 |
| `reserveModel` | 预约模式 |
| `reserveTime` | 预约时间 |
| `reserveTitle` | 预约设置 |
| `reserveing` | 预约中 |
| `resetSet` | 恢复默认设置 |
| `resetSetTip` | 确认恢复到默认设置吗？ |
| `retryScan` | 重新连接 |
| `saturday` | 周六 |
| `saveTitle` | 保存 |
| `scaning` | 搜索中 |
| `sendCompletedTip` | 传输文件完成 |
| `sendEmail` | 发送邮件 |
| `sendEmailFailed` | 发送邮件失败 |
| `sendEmailTip` | 为了便于解决您反馈的意见或问题，建议直接发送邮件 |
| `sendFailureTip` | 传输文件失败，请稍候再试 |
| `sendPreparingTip` | 准备升级 |
| `sendingTip` | 传输文件中 |
| `signUp` | 用户注册 |
| `silentMode` | 静音模式 |
| `simplifiedChinese` | 简体中文(Simplified Chinese) |
| `standby` | 空闲中 |
| `standstillTime` | 停顿时间<br>(S) |
| `startReserve` | 开始预约 |
| `startTitle` | 开始 |
| `stopTip` | 紧急停止 |
| `stopTitle` | 停止 |
| `submitTitle` | 提交 |
| `sunday` | 周日 |
| `targetTemperature` | 目标温度 |
| `tempSetTitle` | 预设加热温度 |
| `thursday` | 周四 |
| `tipModelTitle` | 提示方式 |
| `totalCups` | 总杯数 |
| `tuesday` | 周二 |
| `updateBackTip` | 当前正在进行设备升级，确认退出升级？ |
| `upgradeFailureTip` | 设备升级失败，请重新升级 |
| `upgradeTip` | 升级 |
| `userCenter` | 用户中心 |
| `userEmail` | 用户邮箱 |
| `userPassword` | 用户密码 |
| `versionInformation` | 版本信息 |
| `wednesday` | 周三 |
| `week` | 周 |
| `whetherDisconnect` | 是否断开设备连接？ |
| `whetherSwitch` | 是否切换连接的设备 |
| `year` | 年 |

---

## 附录 B：路由表（A）

| 路由 | 页面 / 说明（路由 A；页面映射 B） |
|---|---|
| `/` | welcome_page（启动/版本检查） |
| `/main` | main_page（主框架/菜单） |
| `/device` | device_page（我的设备：已连接/未连接/附近/待升级） |
| `/baseConnect` | base_connect_page（连接承接，参数 deviceId） |
| `/deviceEdit` | device_edit_page（设备名称编辑） |
| `/pcmDeviceSet` | pcm/device_set_page（个性设置：温度/流速/三时间） |
| `/pcmReserve` | pcm/pcm_reserve_page（预约设置） |
| `/pcmHistory` | pcm/pcm_history_page（健康/历史杯数） |
| `/pcmProductDescription` | pcm/pcm_product_description_page（产品说明） |
| `/reserve` | reserve_page（通用预约） |
| `/tempList` | temp_list_page（温度预设列表） |
| `/tempListSet` | tempsetting_page（温度预设设置） |
| `/history` | history_page（历史记录） |
| `/setting` | setting/setting_page（设置） |
| `/deviceinfo` | setting/deviceinfo_page（设备信息：型号/固件/硬件/MAC/厂家） |
| `/deviceVersion` | setting/device_version_page（版本信息） |
| `/device/device_upgrade` | setting/device_update_page（固件升级） |
| `/language` | setting/language_page（9 语言切换） |
| `/protocolPrivacy` | setting/protocol_privacy_page（隐私声明/用户协议） |
| `/productDescription` | product_description_page（产品说明） |
| `/feedback` | feedback_page（意见反馈） |
| `/helpAndFeedback` | help_feeback_page（帮助与反馈） |
| `/email` | email_page（邮件联系） |
| `/userCenter` | user/user_center_page（用户中心） |
| `/login` | user/mine_login_page（登录） |
| `/registe` | user/mine_registe_page（注册） |
| `/forgetPassword` | 忘记密码流程（B） |
| `/change_password` | user/change_password_page（修改密码） |

---

## 附录 C：应用枚举全表（A，来自 `objs.txt`）

| 枚举 | 值（名称=数值） |
|---|---|
| `WorkMode` | hotWater=0, hotExtraction=1, extraction=2 |
| `BrewMode`（0x02 首字节，真机确认） | heat=0, heatAndExtract=1, extract=2 |
| `PcmMode`（APK 预约枚举） | hotExtraction=0, hotWater=1, onlyExtraction=2 |
| `ReservationMode`（0x23 首字节） | heatAndExtract=0, heat=1, extract=2 |
| `PcmDeviceState` | standby=0, hotExtractioning=1, hotExtractionComplete=2, coldExtractioning=3, coldExtractionComplete=4, hotWatering=5, hotWaterComplete=6 |
| `WorkErrorCode` | normal=0, dryBurning=1, shortCircuit=2, openCircuit=3, lowBatteryHot=4, lowBattery=5 |
| `PcmWorkErrorCode` | normal=0, dryBurning=1, batteryOverheating=2, heatingShortCircuit=3, lowBatteryHot=4, lowBattery=5 |
| `ConnectResultType` | connected=0, notFindDevice=1, btNotOpen=2, upgradeDevice=3 |
| `DeviceConnectionFailure` | bluetoothOff=0, notFound=1, timestampTimeout=2, disconnected=3, servicesUnavailable=4 |
| `DeviceState` | standby=0, heating=1, finishedHeating=2, keepingWarm=3, finishedKeepingWarm=4, coolingDown=5 |
| `ChargeState` | noCharging=0, charging=1, chargingFull=2 |
| `TipMode` | silent=0, alarm=1 |
| `AppointMode` | turnOn=0, turnOff=1 |
| `UpgradeState` | notStart=0, connectingUpgradeDeviceFailure=4, sendPreparing=5, sending=6, sendCompleted=7, sendFailure=8, commandException=9 |
| `UpgradePageState` | deviceNeedUpgrade=0, deviceIsLatestVersion=1, deviceUpgrading=2, connectingUpgradeDevice=3, connectDeviceFailedRetry=4, loadingFirmwareInfo=5 |
| `PcmProtocolMode` | unknown=0, tryingNew=1, tryingLegacy=2, xor=3, legacy=4 |
| `MyThemeMode` | pcm=0, smartMug=1 |

> `ChargeState` 只是 APK 里的枚举：PCM03S-MAX 的 `0x00` 回包首字节恒为 `0x01`，不能当充电态；App 不显示充电中。

---

## 附录 D：Flutter 图片资源清单（A，2x 目录，3x/4x 同名）

`dianliang_tubiao0`, `dianliang_tubiao1`, `dianliang_tubiao2`, `dianliang_tubiao3`, `dianliang_tubiao4`, `eye_closed`, `eye_opend`, `list_icon_bzfk_1`, `list_icon_bzfk_2`, `list_icon_jkgl_1`, `list_icon_jkgl_2`, `list_icon_jsq_1`, `list_icon_jsq_2`, `list_icon_set_1`, `list_icon_set_2`, `list_icon_wdys_1`, `list_icon_wdys_2`, `list_icon_yhzx_1`, `list_icon_yhzx_2`, `list_icon_yysz_1`, `list_icon_yysz_2`, `logo`, `powe_rbg_1`, `powe_rbg_2`, `power_0`, `power_1`, `power_2`, `power_3`, `power_4`, `power_5`, `power_6`, `power_sd_1`, `power_sd_2`, `privacy_agree`, `privacy_disagree`, `switch`, `sy_button_danwei_1`, `sy_button_danwei_2`, `sy_button_kaishi_1`, `sy_button_kaishi_2`, `sy_button_shezhi`, `sy_button_zanting_1`, `sy_button_zanting_2`

---

## 附录 E：技术字符串与常量（A/B）

| 类别 | 内容 |
|---|---|
| BLE 设备前缀 | `BL_PCM03`、`M14PRO`（真机：广播名为工厂名 `Hi-t-1292G0_405A`，厂商 ID `0xFFFF`、负载 `5a40b4a56678`） |
| BLE UUID | `FFF0`、`FFF1`、`FFF2`、CCCD `00002902-0000-1000-8000-00805f9b34fb` |
| 分包状态 | `FragStatus`：noFrag / fristPack / fraging / lastPack |
| 命令重试 | `resendTimes=3`、`timeout=4`、`reSend/withCompleter/isClear` |
| DB | `tmy_ec.db`；表 `preset/device/cups`（DDL 见 §5） |
| API | `https://service-f6h030vi-1256418151.gz.apigw.tencentcs.com/release/api`、`…/api/blade-auth` |
| CDN | `https://cdn.timeyaa.com/pmc03/{cn,en}/`、`…/PCM03S/…`、`…/PCM03SPRO/…`、`…/PCM03SMAX/…` |
| 日志 | `BLE scan raw/parsed/ignored`、`PCM disconnect failed`、`new Device:`、`连接设备失败，尝试次数:`、`unsupported productId` |
| 音频 | `assets/audio/{bibi,bugu,didi,dingdong}.mp3` |
| 导出 | Excel：Sheet `历史记录`，表头 序号/设备ID/日期/杯数 |
| 温度换算 | 模型以 ℉ 存储；`(v-32)/1.8` 显示 ℃；保存 `℃×1.8+32` 四舍五入 |
