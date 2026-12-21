# 发版说明（HappyRun）

> 状态：行为规格已同步当前标准；真机核验与远程 CI 待验证，未验证前不得宣称可发版。
> 相关：`AGENT.md` 第 9–10 节 / `docs/prototype.md` §10、§12。

---

## 1. 发版前自动检查（远程 CI 待验证）

| 检查 | 命令 / 工作流 | 期望 |
|---|---|---|
| 编译 | 见下方 §2 | `BUILD SUCCESSFUL`，**ArkTS 0 error 0 warning**（仅“未配置签名”提示） |
| 协议自测 | `./scripts/run-protocol-tests.sh` | 全部用例通过（协议、控制、豆仓/记录、表单、贴纸） |
| 静态检查 | `./scripts/check-quality.sh`：独立 `tsc --strict`（平台无关 `.ts`）+ 资源脚本（`string.json`）；CodeLinter 仍覆 `.ets` | 通过；远程 CI 待实跑验证 |
| main CI | `protocol-tests.yml`（`main` push / PR） | 测试 + 静态检查 + unsigned HAP（+ `SHA256SUMS.txt`）；远程待验证 |
| CI 出包 | `beta-build.yml` / `release-build.yml`：依赖同一 verify 门禁 | 必备 unsigned HAP、APP ZIP、`SHA256SUMS.txt`，缺一失败；远程待验证 |
| CI SDK 适配 | `setup-ohos@v2` 的 `26.0.0.821` 是 CLI 工具包版本（内置 SDK 26.0.0.x / API 26），非 SDK 版本 | 适配校验生效；`compatibleSdkVersion` 保持 `6.1.0(23)`（API 23 不变） |
| 素材合规 | 人工 | 无 APK 图片/图标/音效；图标由 `scripts/generate_icon.py` 生成 |
| 文案 | 人工 | 与 `docs/prototype.md` 附录 A 一致（已逐键比对） |
| 版本号 | `AppScope/app.json5` | `versionCode` 递增、`versionName` 同步 |

## 2. 构建与签名

### 2.1 命令行（unsigned 构建）

```bash
export DEVECO_SDK_HOME=/Applications/DevEco-Studio.app/Contents/sdk
/Applications/DevEco-Studio.app/Contents/tools/hvigor/bin/hvigorw \
  --mode module -p product=default -p module=entry@default assembleHap --no-daemon
# entry/build/default/outputs/default/entry-default-unsigned.hap
```

> unsigned HAP 仅用于构建留档或后续本地重新签名；HarmonyOS 真机安装要求 HAP 签名，直接 `hdc install` 安装 unsigned HAP 会报 `9568332 install sign info inconsistent`。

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

CI 门禁/工作流如下（工作流与脚本已实现，**远程 CI 尚未实跑验证**），全部只产出 unsigned 包（CI 侧不保存签名材料）：

| 门禁 / 工作流 | 触发 | 前置 / 产物 | 发布 |
|---|---|---|---|
| `protocol-tests.yml`（main CI） | `main` push / PR | 经 `build-unsigned.yml` verify（测试+静态检查）→ unsigned HAP + `SHA256SUMS.txt` | — |
| `build-unsigned.yml` | 被 protocol-tests / beta / release 复用（channel `ci`/`beta`/`release`） | `ci`：unsigned HAP + 校验和；`beta/release`：unsigned HAP + APP ZIP + 校验和（**必备**） | — |
| `beta-build.yml` | 推送 `v*-beta*` 标签 / 手动 | 依赖同一 verify 门禁；必备 unsigned HAP + APP ZIP + 校验和 | **预发布（Prerelease）**，标题 `HappyRun <ver> Beta` |
| `release-build.yml` | 推送 `v*` 正式标签（非 beta）/ 手动 | 依赖同一 verify 门禁；必备 unsigned HAP + APP ZIP + 校验和 | **正式发布**，标题 `HappyRun <ver>` |

流程要点：

1. CI 使用 `ErBWs/setup-ohos@v2`：`version: 26.0.0.821` 是 CLI 工具包版本，内置 SDK 26.0.0.x（API 26），非 SDK 版本（本地为 DevEco 26.0.1.290 / SDK 26.0.1）。`ci-config.py verify-sdk` 校验 action 输出与 `sdk-pkg.json` 为 26.0.0.x/API 26；`prepare` 校验 `compatibleSdkVersion` 仍为 `6.1.0(23)`（API 23 不变），移除 `signingConfig`，将 `modelVersion`/`targetSdkVersion` 从 26.0.1 对齐 26.0.0 并回读校验。
2. `verify` job 跑 `./scripts/run-protocol-tests.sh` 与 `./scripts/check-quality.sh`（独立 `tsc --strict` 平台无关 `.ts` + 资源脚本 `string.json`；CodeLinter 仍覆 `.ets`）；`build` job 仅在 verify 通过后构建（`ci` 只 HAP，`beta/release` HAP+APP）。
3. 版本号取自 `AppScope/app.json5`；`ci-release.py validate` 校验 release 标签为 `v<version>`、beta 为 `v<version>-beta*`、标签指向当前提交且 PR 不可发布；手动触发按版本生成标签。
4. `ci-artifacts.py collect/verify` 严格收集 unsigned HAP、APP ZIP（压成 `happyrun-<ver>-unsigned-app.zip`）与 `SHA256SUMS.txt`，拒绝 signed/缺失/额外文件，缺一失败；Beta 与 Release 互斥。
5. 远程 CI 尚未实跑；工作流与脚本已实现，实际运行结果待验证，未验证不得宣称通过。

本地按 CI 参数出包（使用 DevEco 自带 SDK 26.0.1；与 CI CLI 工具包 26.0.0.821/内置 SDK 26.0.0.x 版本号不同）：

```bash
export DEVECO_SDK_HOME=/Applications/DevEco-Studio.app/Contents/sdk
hvigorw assembleHap --mode module -p product=default -p buildMode=release --no-daemon
hvigorw assembleApp --mode project -p product=default -p buildMode=release --no-daemon
```

## 3. 真机核验清单（设备到货后执行）

以下为待核验项，历史示例仅供对照。任一项失败按“修复点”排查。

### 3.1 基础

- [ ] 安装启动，应用名显示 **HappyRun**，无隐私弹窗，直接进入设备列表
- [ ] 真实 BLE 完整闭环：加号 → 扫描 → 添加 → 连接 → 控制 → 调参 → 断开
- [ ] 杀进程重启：参数/单位/杯数/已添加设备保留，连接态、运行态与预约不恢复
- [ ] 清除本地设置（二次确认）：清除已添加设备、预约和杯数，不影响豆仓与咖啡记录
- [ ] 深色模式、1.3 倍字体下无截断/重叠；材质开关两态均可用

### 3.2 真实 BLE（B 级证据，重点）

| # | 验证项 | 期望 | 失败时修复点 |
|---|---|---|---|
| 1 | 首次扫描/连接权限 | 弹权限申请；拒绝后提示并保持未连接，可再次重试 | `DeviceService.ensurePermission` / `DeviceListPage.onConnect` |
| 2 | 扫描 | 仅手动、固定 12s；关闭/替换/后台/销毁/连接前取消，旧授权/旧超时/旧回调不影响新轮；同非空 ID 合并；名称与厂商强匹配同时列出、仅排序名称优先，FFF0 仅在无强匹配时回退；同名不同 ID 不换地址（历史示例 `Hi-t-1292G0_405A` → `PCM03_405A`） | `HarmonyBleTransport.startScan`（**filters 必须传 null**，空数组会 401）+ `ble-scan-match` + 合并/轮次取消逻辑 |
| 3 | 连接与握手 | 连接前取消扫描；只用所选非空 ID，禁重扫/同名换机。GATT 发现经 `FFF0` 服务、`FFF1` 通知/CCCD、`FFF2` 写入，MTU 失败回退默认继续；`0x04` 握手后须本次会话新鲜有效 `0x00` 才算成功，旧快照无效。握手字节不变（历史样例 `7f 000c …04…` → `7e 0006 89 04 01`） | `PcmLink.handshake`（0x7F + 普通校验和）；协议细节见 `AGENT.md` 第 7 节与 `docs/prototype.md` §10.2 |
| 4 | 温度读写 | 100–204℉，切换单位仅换算显示。`0x16` 回显和 `0x15` 预设值均与写入一致，空包、错值或超时不得报成功 | `parseTempSetting` / `SettingVM` |
| 5 | 状态轮询 | 每秒刷新电量/水温/工作状态/错误码（回包无充电态） | `parseDeviceState` 真机布局 |
| 6 | 三模式启停 | `0x02 [BrewMode,1]` 超时不重发。停止抢占普通请求及重试，发 `[同模式,0]`。仅 ACK 不算成功，须新快照确认工作态或待机 | `toBrewMode` / `PcmLink` |
| 7 | 保存参数 | 流速 1–15、预浸/停顿各 0–10 秒、萃取 30–250 秒步进 10。越界或步进错误不发包。按此顺序直接写秒数，空包、错长、错值或超时均失败 | `0x18` 写 4 字节，`0x17` 读 12 字节取 `[0,1,4,7]` |
| 8 | 恢复默认 | 仅下发 `0x20`（6 字节 0）与 `0x23`（2 字节 0），再读 `0x15`/`0x17`；回读有效后采用设备实际值。序列待真机核验 | `PcmCommands.reset()` / `SettingVM.resetToDefaults()`（**B**） |
| 9 | 计杯 | 萃取类自然完成仅 +1，重复快照不累加。启动失败、仅加热、手停或断连不计 | `ControlVM` 快照监听的工作中→完成态边沿 |
| 10 | 初始化失败或意外断连 | 标记未连接，清理请求、轮询、定时器、监听及 GATT（含关闭 client）。断连冻结读数，重连按新会话快照恢复，旧会话回包丢弃 | `PcmLink.handleConnectionChange` → `ControlVM.handleUnexpectedDisconnect` |
| 11 | 蓝牙关闭与能力 | 无能力/权限拒绝/蓝牙关闭/扫描启动失败分别提示，不互相误报；内部 `CANCELED` 不报错；连接前蓝牙关闭拦截并提示「手机蓝牙已关闭，请打开手机蓝牙」 | `DeviceService.isBleSupported/ensurePermission/scan` + `DeviceAddSheet` |
| 12 | 后台回前台 | 进入后台取消扫描；回到前台不自动恢复扫描，仅补一次设备状态读，状态不滞后 | `EntryAbility.onBackground/onForeground` → 扫描取消 + `DeviceService.refresh` |
| 13 | 记录编辑 | 记录详情 → 编辑记录，字段预填；同豆改量按差额调整库存，换豆先退旧豆再扣新豆；取消不变 | `CoffeeLogEditPage` + `CoffeeLogVM.update/adjustStock` |
| 14 | 豆仓细节 | 海拔可输入 `1200~1900`；书架视图中抠图 PNG 无矩形灰色边框/投影 | `BeanEditPage` 海拔输入 + `BeanCellarPage.shelfBag` |
| 15 | 单次预约 | 启用开关仅进入编辑态，显式确认后生效并绑定设备 ID 和具体日期时间；到点仅原设备在线空闲时启动一次。断连、换设备或清除设置即取消，重连、错过、失败均不补发，次日不重复 | 本地预约与连接生命周期 |
| 16 | 扫描生命周期 | 仅手动、12s；关闭搜索页/卡片、替换、进后台、页面/Ability 销毁、连接前取消；旧权限/旧定时器/旧广播回调不影响新轮；回前台不自动扫描 | `DeviceService.scan` / `HarmonyBleTransport` / `DeviceAddSheet` / `EntryAbility` |
| 17 | 匹配与合并 | 同轮同非空 ID 合并为一条，空 ID 不合并且不可连接；名称与厂商强匹配同时列出、仅排序名称优先；无任何强匹配时回退仅 `FFF0` | `ble-scan-match.ts` + 合并逻辑 |
| 18 | 日志脱敏 | 全环境不输出设备 ID/地址/名称、广播/扫描响应、GATT 收发内容、异常文本或用户输入；仅固定事件/计数/数值码 | `BleLog` 统一出口 + `harmony-ble-transport` / `device-service` / `pcm-link` / `EntryAbility` |

> 真机 BLE 排查：`hdc shell "hilog | grep HappyRunBle"` 仅输出固定事件、计数与数值码（如 `ScanStatus`、连接失败码、GATT/平台错误码、计数），不得打印设备 ID/名、广播/收发内容或异常文本。

### 3.3 第二阶段豆仓/咖啡记录持久化（真机待验证）

> 以下为第二阶段验收项，**真机待验证**，未通过前不得宣称已验证。

- [ ] 冷启动：正式文件不存在时读取旧偏好库 `happyrun_beans` 两个键；首次有效变更写入 `filesDir/library-v1.json` 版本 1，旧库保留
- [ ] 旧编码：旧豆子/旧咖啡记录字段保持可读；用量/金额展示最多 6 位小数，库存扣减/退回按 1e-6 运算，不承诺对旧金额做存储舍入；容量 ml/oz 往返保真
- [ ] 写入可靠性：同目录临时文件完整写入并同步、校验后 rename；损坏或读取失败阻止写入且可重试；旧版降级不可读新变更
- [ ] 换豆失败：保存失败保留草稿，库存不误扣/不误退；串行变更无交叉覆盖
- [ ] 换图：保存成功后回收无引用旧图；换图失败、取消编辑或退出清理草稿并保留原数据
- [ ] 取消：编辑/删除取消不改变豆仓、记录与库存
- [ ] 重启：冷启动后豆仓/记录/小数库存/贴纸引用一致；清除本地设置不影响此数据
- [ ] 日期与自然日：`BeanRules` 日期解析拒绝非法公历日期（如 `2025-02-30` 不归一），旧库日期存储兼容不变；跨夏令时相邻自然日、熟成天数与周/月/年桶正确

### 3.4 本地回归

> 当前应用只保留真实 BLE 形态，演示模式、演示测试页、连接方式开关、模拟设备均已删除。
> 本地回归以 `./scripts/run-protocol-tests.sh`（协议/控制/豆仓记录/表单/贴纸）+ `./scripts/check-quality.sh`（独立 `tsc --strict` + 资源脚本；CodeLinter 覆 `.ets`）+ 真机走查为准；远程 CI 待实跑验证。

### 3.5 大图与大数据量（真机待验证）

> 以下为性能与数据量验收项，**真机待验证**，未验证前不得宣称通过。

- [ ] 12/48MP 照片选择、异步复制、最长边 2048 不放大解码、分割串行、失败回退原图并提示：记录峰值内存与处理耗时；连续取消/换图后无残留草稿文件
- [ ] 咖啡描边 TaskPool：大图处理不阻塞主线程，描边失败保留无描边前景（不承诺提示）
- [ ] 千条咖啡记录：记录日历索引同版本不重复全量解码；切日期、全月/今天、编辑删除后数据一致，滚动与输入流畅
- [ ] 杯数统计：`stats.cups` 日期索引在周/月/年及周期切换下正确，与咖啡记录数据分离
- [ ] 百张豆卡：豆仓只按数据变化刷新，筛选/排序/堆叠展开跟手，编辑/删除后不残留旧卡片，豆仓刷新耗时与内存

### 3.6 远程 CI（待验证）

> 以下为 CI 门禁验证项，**远程 CI 尚未实跑**；工作流与脚本已实现，需实际运行后逐项确认。

- [ ] `protocol-tests.yml`（main push/PR）：`build-unsigned.yml` verify 通过测试 + 静态检查（`scripts/check-quality.sh`：独立 `tsc --strict` 平台无关 `.ts` + 资源脚本；CodeLinter 仍覆 `.ets`）并产出 unsigned HAP + `SHA256SUMS.txt`，不发布 Release
- [ ] `beta-build.yml` / `release-build.yml`：依赖同一 verify 门禁；必备 unsigned HAP + APP ZIP + `SHA256SUMS.txt`，缺一失败（无 `continue-on-error`/仅发 HAP 降级）；发布前标签/版本/产物/校验和校验通过
- [ ] SDK 适配：`setup-ohos@v2` 的 `26.0.0.821` 为 CLI 工具包版本（内置 SDK 26.0.0.x/API 26），`ci-config.py verify-sdk` 校验输出与 `sdk-pkg.json`；`prepare` 校验移除签名与 `modelVersion`/`targetSdkVersion` 26.0.0 适配生效，`compatibleSdkVersion` 仍 `6.1.0(23)`（API 23 不变）
- [ ] Beta/Release 互斥、手动触发标签、Release 资产齐全（保留实跑记录）

## 4. 发版流程

### 4.1 发版（1.0.4，历史记录）

> 1.0.4 已发布（2026-12-10），以下为历史记录；后续版本须同时满足 §2.4、§3.6 与 §3，未验证不得宣称可发版。

1. 改 `AppScope/app.json5` 的 `versionName`（当前 `1.0.4`）与 `versionCode`（`major×1e6 + minor×1e3 + patch×10`）；
2. 本地 `./scripts/run-protocol-tests.sh` + `hvigorw assembleHap ... -p buildMode=release`；
3. 提交并推送 → 打**签名标签** `git tag -s v1.0.4 -m "HappyRun 1.0.4"` → `git push origin v1.0.4`；
4. 历史流程为 `release-build` 自动出包并发布正式 Release（含 unsigned HAP/APP 与校验和）；现行要求见 §2.4/§3.6，远程 CI 待验证。

### 4.2 正式版（真机核验通过后）

1. 按 §3 全量走查，修复 B 级协议差异（若有）；
2. 更新 `AGENT.md`（真机核验结论与协议修正）与 `docs/prototype.md`（把 B 级标为 A 级）；
3. 升版本号 → 提交 → 打标签 `git tag -s v<version> -m "HappyRun <version>"` → 推送标签；
4. `release-build` 在通过测试门禁且必备 unsigned HAP、APP ZIP、`SHA256SUMS.txt` 齐全后发布正式 Release（远程 CI 待验证）；
5. 归档带签名（本地重新签名）的 HAP/APP 与对应 commit。

## 5. 已知非阻塞项

- 设备重命名（决策明确不做）。
- 产品说明、OTA、账号、历史导出、多语言、主题切换（按 C 裁剪）。
- `ConnectFailure` 使用项目自用枚举，未复刻 APK 的 0–4 编号（行为一致）。
- `TemperatureUnit` 的 0/1 语义在反汇编中不可辨，未复刻；单位不下发设备。
- 真机核验（含扫描/匹配/日志脱敏）与远程 CI 均未实际验证，未验证前不得宣称通过或具备发版条件。
