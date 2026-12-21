<div align="center">

<img src="AppScope/resources/base/media/app_icon.png" width="112" alt="HappyRun Logo">

# HappyRun

**Cera+ 咖啡机控制 · 豆仓管理 · 饮咖记录**

发现 · 连接 · 控制 · 萃取 · 豆仓 · 记录

[![HarmonyOS NEXT](https://img.shields.io/badge/HarmonyOS-NEXT-0A59F7?logo=harmonyos&logoColor=white)](https://developer.huawei.com/consumer/cn/harmonyos/)
[![API](https://img.shields.io/badge/API-23%2B-2FB89A)](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/)
[![Version](https://img.shields.io/badge/version-1.0.4-black)](https://github.com/sseaan/HappyRun/releases)
[![BLE](https://img.shields.io/badge/BLE-PCM03S--MAX-E8793A)](AGENT.md)

[功能](#功能) · [截图](#截图) · [技术栈](#技术栈) · [快速开始](#快速开始) · [构建](#构建) · [文档](#文档) · [隐私](#隐私与安全)

</div>

## 简介

HappyRun 是**支持 Cera+ 咖啡机（如 PCM03S-MAX）控制的咖啡工具应用**，支持设备操控、豆仓管理和饮咖记录，围绕“本地优先、真实连接、顺手记录”设计：

- **设备发现与连接**：BLE 手动扫描（12 秒）、名称/厂商匹配、连接过渡、重连与异常恢复；
- **咖啡机控制**：温度环、三种工作模式、紧急停止、工作中参数锁定；
- **豆仓管理**：书架/堆叠双视图、开封/拼配/烘焙度筛选、克价、剩余克数、每支豆子可调的养豆/赏味天数；
- **豆子档案**：相册选图、CoreVisionKit 主体抠图、烘焙商、拼配成分、开封/冷藏状态时间轴、累计已减少克数、萃取参数（豆重/液重/时间/水温/磨粉粗细/流速）；
- **咖啡记录**：月历、今日咖啡因/糖/热量、容量 ml/oz、使用豆量、品类、评分与花费，支持照片自动抠图贴纸（列表缩略图 + 月历叠加），全部手动记录；
- **健康管理**：周/月/年杯数统计，与咖啡记录分开；
- **本地优先**：无账号、无云端、无网络请求，数据仅保存在本机 Preferences 与沙箱文件。

> 当前版本：`1.0.4`<br>
> 最低兼容：HarmonyOS 6.1.0（API 23）<br>
> 开发/构建环境：DevEco Studio 26.0.1.290 / SDK 26.0.1（API 26）<br>
> 真机与远程 CI：待验证（见 [`docs/release.md`](docs/release.md)）

## 功能

| 模块 | 主要能力 |
|---|---|
| **设备** | BLE 手动扫描（12 秒）、名称/厂商匹配（名称排序优先，FFF0 仅无强匹配回退）、添加设备、多设备列表、连接/重连、信号与电量 |
| **控制** | 当前/预设温度、加热萃取/仅萃取/仅加热、紧急停止、状态机、℃/℉、退出/断连恢复 |
| **豆仓** | 书架默认视图、堆叠视图滚动跟手展开、三组筛选、三种排序、剩余克数、每豆养豆/赏味天数、熟成等效天数 |
| **豆子** | 新增/编辑/详情、相册图片、主体抠图、克价、烘焙度、处理法、风味、烘焙商、拼配成分、存放状态时间轴、每豆养豆/赏味天数、减少克数、萃取参数 |
| **记录** | 月历、全月/今天列表切换、今日摄入卡、咖啡记录列表/详情/编辑、手动咖啡因/糖/热量、品类与容量、使用豆量 |
| **健康** | 周/月/年杯数统计、设备自然完成萃取后计杯 |
| **设置** | 工作参数、预约、更多设置、本地数据清理；清理设备设置不误删豆仓/记录 |
| **体验** | 底部悬浮导航、根页 Swiper、二级页 SLIDE_RIGHT、自定义底部菜单/详情卡片、沉浸光感降级 |

其他能力：

- 真实 BLE 协议层：帧编解码、XOR 校验、分包重组、命令负载、链路状态机；
- 豆子图片复制到应用沙箱，抠图输出透明 PNG，`canIUse` 不满足时回退原图；
- 咖啡记录照片贴纸：CoreVisionKit 抠图 + 白色描边，主体大小 60%–140%，列表与月历复用同一张透明 PNG；
- 豆仓/记录正式存储为沙箱 `filesDir/library-v1.json`（版本 1，原子写入），旧偏好库 `happyrun_beans` 仅作首次迁移读取；编码字段只追加，旧数据向后兼容；
- 日志全环境脱敏：不输出设备 ID/名称、广播/收发内容或异常文本，仅固定事件/计数/数值码；
- 记录关联豆子时按填写的使用豆量（默认取豆子萃取参数中的豆重，未设置时 18g）扣减剩余，删除记录自动退回；
- 无演示模式、无模拟设备、无网络权限。

## 截图

> 以下为当前 1.0.4 界面；设备页展示空态。

| 设备 | 豆仓（堆叠） | 豆子详情 | 记录 |
|:---:|:---:|:---:|:---:|
| <img src="docs/screenshots/01-device.jpg" width="150" alt="设备列表"> | <img src="docs/screenshots/02-beans.jpg" width="150" alt="豆仓堆叠视图"> | <img src="docs/screenshots/04-bean-detail.jpg" width="150" alt="豆子详情"> | <img src="docs/screenshots/03-record.jpg" width="150" alt="记录页"> |

## 技术栈

| 层级 | 实现 |
|---|---|
| UI | ArkTS / ArkUI 声明式 / HDS（`@kit.UIDesignKit`） |
| 导航 | `HdsNavigation` + 根页 `Swiper` + `HdsNavDestination`（二级页 SLIDE_RIGHT） |
| 数据 | Preferences：`happyrun_settings`（设备/参数/杯数）；`filesDir/library-v1.json`（豆仓/记录正式存储，旧 `happyrun_beans` 仅迁移读取） |
| 连接 | `@kit.ConnectivityKit` BLE：扫描、GATT、通知、MTU、时间戳握手 |
| 图片 | PhotoViewPicker + CoreVisionKit `subjectSegmentation` + 沙箱文件 |
| 材质 | `MaterialPolicy` 统一判断，HDS 材质不可用时回落 `CARD_BG` |
| 构建 | hvigor / DevEco Studio / GitHub Actions |

## 快速开始

### 环境

- DevEco Studio（当前 26.0.1.290）/ HarmonyOS SDK 26.0.1（API 26）
- 兼容基线 HarmonyOS 6.1.0（API 23）
- 模拟器或真机；真机需完成调试签名；真机与远程 CI 待验证

### 本地构建

```bash
export DEVECO_SDK_HOME=/Applications/DevEco-Studio.app/Contents/sdk
/Applications/DevEco-Studio.app/Contents/tools/hvigor/bin/hvigorw \
  --mode module -p product=default -p module=entry@default assembleHap --no-daemon
```

产物：

```text
entry/build/default/outputs/default/entry-default-unsigned.hap   # 未配置签名
entry/build/default/outputs/default/entry-default-signed.hap     # 已配置签名
```

### 侧载安装

```bash
hdc install -r entry/build/default/outputs/default/entry-default-signed.hap
```

### 首次使用

1. 在「设备」点加号扫描附近的 PCM03S-MAX，添加并连接；
2. 在「豆仓」添加咖啡豆，按需上传图片/抠图、设置存放状态；
3. 在「记录」点右下角加号记录一杯咖啡；关联豆子会按填写的使用豆量（默认 18g）扣减剩余；
4. 控制页「健康管理」查看杯数统计，「个性设置/预约/更多设置」调整设备。

## 构建

### CI 门禁与 unsigned 构建

CI 侧不保存签名材料，只产出 unsigned 包；工作流与脚本已实现，远程 CI 尚未实跑（状态见 [`docs/release.md`](docs/release.md)）：

- `main` push / PR（`protocol-tests.yml`）：经 `build-unsigned.yml` verify 跑测试 + 静态检查（`scripts/check-quality.sh`：独立 `tsc --strict` 平台无关 `.ts` + 资源脚本 `string.json`；CodeLinter 仍覆 `.ets`）后构建 unsigned HAP；
- `beta-build`（`v*-beta*` 标签 / 手动）与 `release-build`（`v*` 非 beta / 手动）：复用同一 verify 门禁，必备 unsigned HAP、APP ZIP（`happyrun-<ver>-unsigned-app.zip`）与 `SHA256SUMS.txt`，缺一失败，分别发布 Prerelease / 正式 Release；
- CI 使用 `setup-ohos@v2`：`version: 26.0.0.821` 是 CLI 工具包版本（内置 SDK 26.0.0.x / API 26），非 SDK 版本；`ci-config.py` 校验 SDK 输出/`sdk-pkg.json`，并校验移除 `signingConfig`、`modelVersion`/`targetSdkVersion` 26.0.1→26.0.0 适配生效；`compatibleSdkVersion` 保持 `6.1.0(23)`（API 23 不变）。

> 注意：HarmonyOS 真机安装要求 HAP 签名；直接 `hdc install` 安装 unsigned HAP 会报 `9568332 install sign info inconsistent`，请用 DevEco/本地自动签名重新签名后再侧载。详细流程见 [`docs/release.md`](docs/release.md)。

### 协议自测

```bash
./scripts/run-protocol-tests.sh
```

覆盖协议/链路、控制/设置/预约、豆仓/记录库、表单与贴纸用例，不依赖真机。

### 项目结构

```text
entry/src/main/ets/
├── ability/        UIAbility 入口、存储与 BLE 初始化
├── common/         主题令牌、路由、材质策略、HDS 标题栏
├── components/     温度环、模式按钮、磁贴、电量环、悬浮导航、底部卡片
├── domain/         豆子、咖啡记录、设备状态机、参数换算、固定配置
├── pages/          设备/连接/控制/豆仓/豆子/记录/设置/预约/健康管理
├── services/       BLE 协议层、设备接入/日志脱敏、持久化、图片/贴纸入库
└── viewmodels/     页面状态、业务流程编排、跨页刷新信号
```

分层规则：**页面 → ViewModel → Domain/Service**；页面不持有计时器，`domain` 不依赖 UI，`services` 不依赖页面。更完整的执行标准见 [`AGENT.md`](AGENT.md)。

## 隐私与安全

- 不申请网络权限，不发起网络请求；无账号、无云端、无统计 SDK；
- 只申请 `ohos.permission.ACCESS_BLUETOOTH`（真实 BLE 按需申请）；
- 豆仓、咖啡记录、图片保存在沙箱 `filesDir`（`library-v1.json` 与图片文件），设置保存在 Preferences；旧偏好库仅迁移读取；
- 日志全环境脱敏，仅固定事件/计数/数值码；
- 清理设备设置不会删除豆仓/记录；清空前二次确认；
- 不使用原 APK 的图片、图标、音效；图标与默认豆袋由仓库脚本/ArkUI 绘制；
- 设备协议来自逆向整理与真机日志，不包含厂商凭据或账号信息。

## 文档

| 文档 | 内容 |
|---|---|
| [`AGENT.md`](AGENT.md) | 执行标准：计划、决策、规则、质量门、发版流程 |
| [`docs/design.md`](docs/design.md) | 设计基线：令牌、材质、组件、页面结构、动效 |
| [`docs/prototype.md`](docs/prototype.md) | 行为规格、状态机、BLE 协议、文案原文 |
| [`docs/release.md`](docs/release.md) | 签名、构建、CI 门禁、发版检查清单与真机/远程 CI 待测项 |

## 致谢

- **HarmonyOS / ArkUI / HDS**：系统能力与组件基础；
- **GDUT-Helper**：README 结构、CI 出包与发版流程参考；
- **PCM03S-MAX 逆向资料与真机日志**：设备协议与状态机行为参考（不使用原始素材）；
- 所有参与测试、反馈与提供设备样本的朋友。

## 说明

HappyRun 与 PCM03S-MAX 厂商无隶属关系；设备协议可能随固件调整，请以实际设备为准。仓库当前未附带开源许可证文件，如需复用代码请先联系作者确认授权。
