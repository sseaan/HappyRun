# HappyRun（鸿蒙）

> PCM03S-MAX 咖啡机控制闭环的 HarmonyOS NEXT 原生复刻：发现 → 连接 → 控制 → 调参 → 断开/异常恢复。
> 行为规格来自对原 APK 的逆向整理（**只提取行为与文案，不复用任何素材**），视觉用 ArkUI 原生重新设计。

| 项 | 值 |
|---|---|
| 应用名 | HappyRun（包名 `com.happyrun.app`） |
| 目标设备 | Huawei Mate 80 Pro Max（竖屏） / HarmonyOS NEXT |
| 技术形态 | Stage 模型 + ArkTS / ArkUI，单 `entry` 模块 |
| 工具链 | DevEco Studio 26.0.1.290 / SDK 26.0.1（API 26），兼容基线 6.1.0(23) |
| 连接方式 | **演示模式**（本地模拟，默认）/ **真实 BLE**（`BL_PCM03` 前缀设备） |

## 文档

| 文件 | 作用 |
|---|---|
| `PLAN.md` | 开发计划与里程碑状态 |
| `docs/prototype.md` | 行为规格：页面、状态机、协议（含 BLE 帧格式与命令表）、302 条文案原文 |
| `docs/design.md` | 视觉规范：令牌、沉浸光感、组件、状态视觉 |
| `docs/decisions.md` | 决策台账与逐轮变更记录 |
| `docs/release.md` | 发版流程、发版前检查清单、**真机待测项** |

## 构建

```bash
# 命令行构建 unsigned HAP（无需签名即可在模拟器安装）
export DEVECO_SDK_HOME=/Applications/DevEco-Studio.app/Contents/sdk
/Applications/DevEco-Studio.app/Contents/tools/hvigor/bin/hvigorw \
  --mode module -p product=default -p module=entry@default assembleHap --no-daemon
# 产物：entry/build/default/outputs/default/entry-default-unsigned.hap
```

真机安装需在 DevEco Studio 登录华为账号并生成调试/发布签名，见 `docs/release.md`。

## 自测

协议层（帧编解码 / XOR 变体 / 分包重组 / 命令包 / 链路状态机）用回环传输自测，**不依赖真机**：

```bash
./scripts/run-protocol-tests.sh
```

脚本优先使用 DevEco 自带的 TypeScript，找不到时回退到 `npx`。

## CI 与发版

| 工作流 | 触发 | 作用 |
|---|---|---|
| `protocol-tests` | push / PR | 跑协议层自测 |
| `beta-build` | 标签 `v*-beta*` / 手动 | 构建 unsigned HAP/APP → 预发布 Release |
| `release-build` | 标签 `v*`（非 beta）/ 手动 | 构建 unsigned HAP/APP → 正式 Release |

CI 侧不保存任何签名材料，产物均为 `unsigned`；签名与上架步骤见 `docs/release.md`。

## 目录

```
entry/src/main/ets/
├─ pages/          设备列表 / 搜索 / 连接过渡 / 控制首页 / 个性设置 / 预约 / 健康 / 更多设置 / 演示测试
├─ components/     温度环、模式按钮、磁贴、电量环、悬浮操作栏等
├─ viewmodels/     DeviceListVM / ConnectVM / ControlVM / SettingVM / CupStatsVM / AppointmentVM
├─ domain/         状态机与枚举、参数与单位换算、演示数值唯一来源
├─ services/       设备接入门面 + BLE 协议层（帧/命令/链路/传输）+ 持久化
└─ common/         主题令牌、文案映射、路由、材质策略
```

分层规则：**页面 → ViewModel → Domain/Service**；页面不持有计时器，`domain` 不依赖 UI，`services` 不依赖页面。

## 合规

- 全部视觉素材自制（`scripts/generate_icon.py` 生成图标），不使用 APK 的图片、图标、音效。
- 演示数值集中在 `domain/mock-config.ts`，界面在演示模式下有「模拟 / 演示数据」标识。
- 只申请 `ohos.permission.ACCESS_BLUETOOTH`（真实模式按需申请），无网络请求。
