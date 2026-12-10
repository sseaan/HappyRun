# 发版说明（HappyRun）

> 状态：**代码侧已具备发版条件**，只剩「真机核验」一项待设备到货后执行。
> 相关：`AGENT.md` 第 9–10 节 / `docs/prototype.md` §12。

---

## 1. 发版前自动检查（已可执行）

| 检查 | 命令 / 工作流 | 期望 |
|---|---|---|
| 编译 | 见下方 §2 | `BUILD SUCCESSFUL`，**ArkTS 0 error 0 warning**（仅“未配置签名”提示） |
| 协议自测 | `./scripts/run-protocol-tests.sh` | `protocol tests: all passed` + `link tests: all passed` |
| CI 协议自测 | `protocol-tests` 工作流（push / PR） | 绿色 |
| CI 出包 | `Beta build` / `Release build` 工作流 | 产出 unsigned HAP/APP + Release 资产 |
| 素材合规 | 人工 | 无 APK 图片/图标/音效；图标由 `scripts/generate_icon.py` 生成 |
| 文案 | 人工 | 与 `docs/prototype.md` 附录 A 一致（已逐键比对） |
| 版本号 | `AppScope/app.json5` | `versionCode` 递增、`versionName` 同步 |

## 2. 构建与签名

### 2.1 命令行（unsigned，模拟器可直接安装）

```bash
export DEVECO_SDK_HOME=/Applications/DevEco-Studio.app/Contents/sdk
/Applications/DevEco-Studio.app/Contents/tools/hvigor/bin/hvigorw \
  --mode module -p product=default -p module=entry@default assembleHap --no-daemon
# entry/build/default/outputs/default/entry-default-unsigned.hap
```

### 2.2 真机 / 发布签名（需华为账号）

1. DevEco Studio → `File > Project Structure > Signing Configs` → 勾选 `Automatically generate signature`（或导入已有 `.p12` + `.cer` + `.p7b`）；
2. 生成后会写入 `build-profile.json5` 的 `app.signingConfigs`，**不要提交证书与密码**；
3. 出包（两种产物都已验证可生成，未配置签名时后缀为 `unsigned`）：
   ```bash
   # 安装用 HAP
   /Applications/DevEco-Studio.app/Contents/tools/hvigor/bin/hvigorw \
     --mode module -p product=default -p module=entry@default assembleHap --no-daemon
   # 上架用 APP（AppGallery Connect）
   /Applications/DevEco-Studio.app/Contents/tools/hvigor/bin/hvigorw \
     --mode project -p product=default assembleApp --no-daemon
   ```
   - HAP：`entry/build/default/outputs/default/entry-default-{unsigned,signed}.hap`
   - APP：`build/outputs/default/HappyRun-default-{unsigned,signed}.app`
   - 未配置签名时两个任务都只产出 `unsigned`，安装到真机前必须先配好签名。

### 2.3 安装

```bash
hdc install -r entry/build/default/outputs/default/entry-default-signed.hap
```

### 2.4 CI 构建与发版通道（GitHub Actions）

三个工作流分工如下，**全部只产出 unsigned 包**（CI 侧不保存任何签名材料）：

| 工作流 | 触发 | 产物 | 发布 |
|---|---|---|---|
| `protocol-tests.yml` | push / PR | — | — |
| `build-unsigned.yml` | 被下面两个复用 | `happyrun-<ver>-unsigned.hap`、`happyrun-<ver>-unsigned-app.zip` + `SHA256SUMS.txt` | — |
| `beta-build.yml` | 推送 `v*-beta*` 标签 / 手动 | 同上 | **预发布（Prerelease）**，标题 `HappyRun <ver> Beta` |
| `release-build.yml` | 推送 `v*` 正式标签（非 beta）/ 手动 | 同上 | **正式发布**，标题 `HappyRun <ver>` |

流程要点：

1. CI 使用 `ErBWs/setup-ohos@v2`（SDK `26.0.0.821`），构建前自动去掉 `signingConfig` 并把 `modelVersion` / `targetSdkVersion` 对齐到 `26.0.0`；
2. 构建命令：`hvigorw assembleHap --mode module -p product=default -p buildMode=release`，APP 用 `assembleApp --mode project`；
3. 版本号取自 `AppScope/app.json5`，**发版前先改版本号并提交**，再打标签；
4. GitHub Release 资产不允许 `.app` 扩展名，APP 包会压成 `happyrun-<ver>-unsigned-app.zip`；
5. Beta 与 Release 互斥：`release-build` 会跳过含 `beta` 的标签；
6. 手动触发（不打标签）时，Beta 自动用 `v<version>-beta`、Release 用 `v<version>` 作为标签。

本地模拟 CI 出包（不装 SDK 时用 DevEco 自带 SDK）：

```bash
export DEVECO_SDK_HOME=/Applications/DevEco-Studio.app/Contents/sdk
hvigorw assembleHap --mode module -p product=default -p buildMode=release --no-daemon
hvigorw assembleApp --mode project -p product=default -p buildMode=release --no-daemon
```

## 3. 真机核验清单（设备到货后执行）

以下项**代码已完成、但只能在真机上确认**。按顺序执行，任一项失败按“修复点”处理。

### 3.1 基础

- [ ] 安装启动，应用名显示 **HappyRun**，无隐私弹窗，直接进入设备列表
- [ ] 真实 BLE 完整闭环：加号 → 扫描 → 添加 → 连接 → 控制 → 调参 → 断开
- [ ] 杀进程重启：参数/单位/杯数/已添加设备保留，连接态与运行态不恢复
- [ ] 深色模式、1.3 倍字体下无截断/重叠；材质开关两态均可用

### 3.2 真实 BLE（B 级证据，重点）

| # | 验证项 | 期望 | 失败时修复点 |
|---|---|---|---|
| 1 | 首次扫描/连接权限 | 弹权限申请；拒绝后提示并保持未连接，可再次重试 | `DeviceService.ensurePermission` / `DeviceListPage.onConnect` |
| 2 | 扫描 | 只列出受支持机型；12s 内结束（真机已通过：实机广播名为工厂名 `Hi-t-1292G0_405A`，列表显示 `PCM03_405A`） | `HarmonyBleTransport.startScan`（**filters 必须传 null**，空数组会 401）+ `ble-scan-match` 四层匹配 |
| 3 | 连接与握手 | 连接 + 服务发现 + MTU + 通知 + 时间戳握手全部通过（**真机 2026-12-06 验过**）：`7f 000c …04…` → `7e 0006 89 04 01` | `PcmLink.handshake`（0x7F + 普通校验和）；协议细节见 `AGENT.md` 第 7 节与 `docs/prototype.md` |
| 4 | 读温度设置 | 控制页预设温度 = 设备实际值；范围 100–208℉ | `parseTempSetting` 字节 0/1/2 |
| 5 | 状态轮询 | 每秒刷新电量/水温/工作状态/错误码（回包无充电态） | `parseDeviceState` 真机布局 |
| 6 | 开始/停止 | 加热萃取 / 萃取 / 加热 三种模式启动正确，停止回待机 | `toBrewMode` 映射 + `0x02` 负载（**真机/CeraLib：`[BrewMode, 开关]`，0=加热/1=加热萃取/2=仅萃取**） |
| 7 | 保存参数 | 写入后回读一致；不一致提示“操作失败” | `0x18` 负载顺序（**真机/第三方：流速/预浸/停顿/萃取，流速 1–15**）+ `SettingVM` 回读 |
| 8 | 恢复默认 | `0x20/0x23/0x02/0x19/0x17` 序列被设备接受 | `PcmCommands.reset()` 6 字节 0 负载（**B**） |
| 9 | 计杯 | 设备自然完成一次萃取/加热萃取后 +1 杯，仅加热不加 | `ControlVM` 快照监听的工作中→完成态边沿 |
| 10 | 意外断连 | 关设备电源/走远：数值冻结、标记未连接、可重连回待机 | `PcmLink.handleConnectionChange` → `ControlVM.handleUnexpectedDisconnect` |
| 11 | 蓝牙关闭 | 连接前拦截并提示「手机蓝牙已关闭，请打开手机蓝牙」 | `DeviceService.isBleSupported` / `DeviceListPage.onConnect` |
| 12 | 后台回前台 | 回到前台状态不滞后（补一次状态读） | `EntryAbility.onForeground` → `DeviceService.refresh` |
| 13 | 记录编辑 | 记录详情 → 编辑记录，字段预填；同豆改量按差额调整库存，换豆先退旧豆再扣新豆；取消不变 | `CoffeeLogEditPage` + `CoffeeLogVM.update/adjustStock` |
| 14 | 豆仓细节 | 海拔可输入 `1200~1900`；书架视图中抠图 PNG 无矩形灰色边框/投影 | `BeanEditPage` 海拔输入 + `BeanCellarPage.shelfBag` |

> 第 3、6、7 项已在真机 / CeraLib 侧对齐；第 8 项的 `0x20` 复位负载仍是 B 级。若现场行为不符，只需改 `services/ble/pcm-commands.ts`（负载布局）或 `pcm-frame.ts`（XOR 变体），其余层不受影响。

> 真机 BLE 排查：`hdc shell "hilog | grep HappyRunBle"` 会打印每条广播的 id/名字/RSSI/AD 内容与匹配结论（`advName` / `advDataName` / `serviceFFF0` / `none`），以及连接各阶段与服务/特征列表。

### 3.3 本地回归

> 当前应用只保留真实 BLE 形态，演示模式、演示测试页、连接方式开关、模拟设备均已删除。
> 本地回归以协议自测 + 真机走查为准。

### 4.1 发版（1.0.4）

1. 改 `AppScope/app.json5` 的 `versionName`（当前 `1.0.4`）与 `versionCode`（`major×1e6 + minor×1e3 + patch×10`）；
2. 本地 `./scripts/run-protocol-tests.sh` + `hvigorw assembleHap ... -p buildMode=release`；
3. 提交并推送 → 打**签名标签** `git tag -s v1.0.4 -m "HappyRun 1.0.4"` → `git push origin v1.0.4`；
4. `release-build` 自动出包并发布正式 Release（含 unsigned HAP/APP 与校验和）。

### 4.2 正式版（真机核验通过后）

1. 按 §3 全量走查，修复 B 级协议差异（若有）；
2. 更新 `AGENT.md`（真机核验结论与协议修正）与 `docs/prototype.md`（把 B 级标为 A 级）；
3. 升版本号 → 提交 → 打标签 `git tag -s v<version> -m "HappyRun <version>"` → 推送标签；
4. `release-build` 自动出包并发布正式 Release；
5. 归档带签名（本地重新签名）的 HAP/APP 与对应 commit。

## 5. 已知非阻塞项

- 设备重命名（决策明确不做）。
- 产品说明、OTA、账号、历史导出、多语言、主题切换（按 C 裁剪）。
- `ConnectFailure` 使用项目自用枚举，未复刻 APK 的 0–4 编号（行为一致）。
- `TemperatureUnit` 的 0/1 语义在反汇编中不可辨，未复刻；单位不下发设备。
