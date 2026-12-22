# merchant_app — TKWF ArkTS / HarmonyOS 示例

> Stage 模型示例 App：演示 `tkwf_sdk` 的应用级 Host、会话恢复、认证事件、分页、QueryBuilder、取消/超时、错误分派与 RPC 事件。
> **默认离线可跑**：内置 `DemoHttpClient` 只替换网络层，SDK 的 GraphQL 构建、变量编码、错误映射、重试/取消、事件解析仍真实执行。

## 目录

```text
entry/src/main/ets/
├─ entryability/EntryAbility.ets     # 创建/释放应用级 Host
├─ common/
│  ├─ DemoHostStore.ets              # Host 单例 + bootstrap/dispose
│  ├─ DemoConfig.ets                 # mock/真实端点开关
│  ├─ DemoHttpClient.ets             # 本地 mock HTTP（含 401/429/400/500 场景）
│  └─ DemoErrorPresenter.ets         # DomainClientError -> UI 字段
├─ pages/Index.ets                   # 示例页（登录、搜索、分页、创建、场景）
└─ contract/                         # tkwf-contract emit-arkts 生成，禁止手改
```

## 运行

前提：DevEco Studio 26.0.0.865（hvigor 6.26.9 / ohpm 26.0.0.630 / node 24.14.1），`DEVECO_SDK_HOME` 指向 SDK，`tools\node`、`tools\ohpm\bin`、`tools\hvigor\bin` 在 `PATH`。

一键构建（推荐，自动设置 `DEVECO_SDK_HOME`/`PATH`）：

```powershell
pwsh scripts/build-example.ps1
```

或手动执行：

```powershell
cd examples\merchant_app
ohpm install --all
hvigorw assembleHap --mode module -p product=default -p module=entry@default -p buildMode=debug --no-daemon
hvigorw test --mode module -p module=entry@default -p product=default -p buildMode=debug --no-daemon
```

> 不要用 `devecocli build` / `devecocli run`：它会拒绝 `file:../../../tkwf_sdk` 的外部 HAR 引用（`Path escapes project root`）。用 DevEco Studio 打开本目录，或按上面命令直接跑 `hvigorw`。

模拟器安装（未签名 HAP 可直接装；真机需签名）：

```powershell
hdc -t 127.0.0.1:5555 install entry\build\default\outputs\default\entry-default-unsigned.hap
hdc -t 127.0.0.1:5555 shell aa start -a EntryAbility -b com.tkwf.sample.arkts
```

## 示例覆盖

- **Host 生命周期**：`EntryAbility.onCreate` 创建 Host、`onDestroy` 释放；页面 `aboutToDisappear` 只退订。
- **会话恢复**：`TkwfHost.bootstrap()` 单飞、不联网；Asset Store Kit 持久化会话。
- **搜索**：`TextInput` 防抖 300ms + 每次请求新建 `TkwfCancelToken`，新搜索取消上一条。
- **分页**：`listStores` 的 page/pageSize 增量加载；`StoreRankingViewQueryBuilder` 的 `page/nextPage` 游标分页。
- **创建**：`createStore` 带调用级 `idempotencyKey`；成功后订阅到 `StoreCreated` 事件。
- **错误**：页面按 `err.code` 展示，401/429/校验/500 由 mock 场景按钮触发；429 展示 `retryAfterSeconds`。
- **超时/取消**：所有业务调用带 `timeoutMs`，页面可主动取消当前请求。

**已验证（模拟器）**：HarmonyOS 6.1.1(24) tablet 上登录/分页/搜索/创建+事件/401/429/400/500/Asset 会话恢复（force-stop/relaunch 后仍登录）均通过；截图证据见框架仓 `docs/Arkts/ArkTS鸿蒙示例-模拟器走查证据-2026-12-22.md`。

## 切换到真实后端

编辑 `common/DemoConfig.ets`：

```ts
static readonly useMockTransport: boolean = false;
static readonly endpoint: string = 'https://your-host/graphql';
```

示例默认 `useSecureLogin=true`（Challenge + PBKDF2 + HMAC；mock 已实现 challenge）。真实后端需实现 `requestChallenge` / `loginByContext(SECURE_PASSWORD)`；否则按 G11 显式关闭并登记。

## 已知限制（当前 SDK）

1. **Decimal（v4.10.180/181）**：服务端 `TkwfDecimalType` 输出 JSON 字符串、输入 number/数字字符串；ArkTS `DecimalFieldOperators` 输出无引号字面量、`readDecimal`/`encodeDecimal` 仅接受严格十进制字符串（**v4.10.181 起不 trim，首尾空白拒绝**——自由输入请调用方先 trim/校验）；`salesAmount` 输入可在真实后端使用（示例置空逻辑保留为可选）。Mock 精确识别（`/** @tkwf/decimal */` → `kind:"decimal"`，字段名启发式已删除）由 TS 1.7.0 + mock 1.7.0 同批重生成；SG3 DTO Decimal 集合属性 converter 需框架包 ≥ v4.10.181。
2. **枚举过滤（已修复 v4.10.179）**：QueryBuilder 枚举字段输出无引号 GraphQL 枚举标识符（`status: { eq: Active }`），非法枚举名在 `where` 构造谓词时抛 `DomainClientError(INVALID_ARGUMENT)`；普通字符串仍加引号。示例页面暂未加入枚举过滤演示。
3. **真机验证**：Asset Store Kit / Preferences / NetworkKit / PBKDF2 的真实行为与 `onDeviceTest` 仍需真机/模拟器（C-30）。

详见框架仓 `docs/Arkts/ArkTS鸿蒙支持现状复查与执行指导-2026-12-22.md`。
