# tkwf-arkts-client

TKWF ArkTS（HarmonyOS）客户端 SDK 独立仓（v4.10.170 / D07E P1 正式化，非对外期）。公开仓：<https://github.com/LoongBa/tkwf-arkts-client>。

**相关仓**：Dart/Flutter 客户端 [`tkwf-dart-client`](https://github.com/LoongBa/tkwf-dart-client)；TS 客户端与共享 IR 抽取器/TS emitter [`tkwf-tsclient`](https://github.com/LoongBa/tkwf-tsclient)；设计/指南见框架仓 `docs/D07E-RPC-ArkTS客户端SDK架构-设计方案.md`（v0.7）与 `docs/G07G-RPC-远程过程调用-ArkTS客户端-使用指南.md`。

- `tkwf_sdk/` — 手写运行时 HAR（22 runtime `.ets` + 生成的 `server_error_codes.ets` + `Index.ets`）。只使用 HarmonyOS 系统 Kit，无第三方运行时依赖。
- `examples/merchant_app/` — 正式示例 App（GraphQL-only）；`entry/src/main/ets/contract/` 下 9 个契约文件由 `tkwf-tsclient` 的 ArkTS emitter 从共享 IR 生成。
- `contracts/merchant/` — merchant 示例契约源（`schema.graphql` / `api-contract.json` / `tkwf-codegen.json`）。
- `contracts/error-codes.json` — 框架错误码源（同 `tkwf-tsclient/contracts/error-codes.json`）。
- `fixtures/merchant-contract.ir.json` — 共享抽取器从上述三件套 + config 生成的 IR（入库，可复现）。
- `fixtures/rest-vectors.json` — 共享 REST 向量（`fixtureVersion: 2`，与 TS/Dart/C# 字节一致；`sync-fixtures.mjs` 同步 rawfile 与 embedded）。
- `fixtures/cross-sdk-vectors.json` — 跨 SDK 共享夹具（与 [`tkwf-dart-client`](https://github.com/LoongBa/tkwf-dart-client) `fixtures/cross-sdk-vectors.json` 字节一致）；`fixtures/scalar-vectors.json` — ArkTS 标量边界夹具（28 条，Dart/TS 按 D07E §8.3 同步；Decimal 仅字符串）。
- **v4.10.188**：`tkwf_sdk` HAR **0.5.0** — new `runtime/rest_transport.ets` (`RestTransport` / `TkwfRestTransportOptions` / `diffRestRouting` / prefix diagnostics / `X-TKWF-Events` decoding; `RestTransport.isRawResult()` flat-response marker), `TkwfTransportType.Rest` + `TkwfOptions` REST config (endpoint must be host root), `isRawResult()` flat-response decode, `Index.ets` exports **160** (was 152); shared `fixtures/rest-vectors.json` `fixtureVersion: 2` (SHA-256 `27ECDB59…`); Hypium **234/234**, HAP 0 ArkTS errors; no upload API (unchanged boundary).
- **v4.10.185**：`tkwf_sdk` HAR **0.4.0** — host convenience methods unified on `TkwfCallOptions` (`TkwfLoginAsOptions`/`TkwfLoginContextOptions` remove `cancelToken`; `loginAs(u,p,loginOptions?,callOptions?)`, `loginByPassword(u,p,callOptions?)`, `loginByContext(u,c,context?,callOptions?)`, `loginSecure(u,p,callOptions?,cryptoApi?,iterations?,onProgress?)`, `registerSecure(u,p,callOptions?,cryptoApi?,iterations?)`, `logout(broadcast?,callOptions?)`, `ping(callOptions?)`); login-family `request.cancelToken` manual fields removed and `sendRaw` reuses `TkwfContext.executeRequestRaw` (`buildEffective` single source, no dispatchError) — login/logout/ping cancellation is now effective instead of silently ignored; compound login deadline budget; shared fixture `fixtureVersion:6` (`hostCallOptions` 7 cases); Hypium **185/185**, HAP 0 ArkTS errors, exports 152 unchanged.
- **v4.10.184**：`fixtures/merchant-contract.ir.json` `scalarWires` 增 `"UnsignedByte": "number"`（对齐 `@tkwf/tsclient` 1.8.0 单源标量注册表；`emit-arkts` 对 `scalarWires` 做全量键集合校验，旧 IR 缺键会 fail-loud 提示重 extract）；`tkwf_sdk` 运行时代码零改动（版本不变）。
- **v4.10.181**：`tkwf_sdk` HAR **0.3.1** — `readDecimal`/`encodeDecimal` 去 trim，拒绝首尾空白 Decimal 文本（与 TS/Dart/服务端一致；自由输入调用方先 trim/校验）；`scalar-vectors.json` trimmed 用例改 reject（SHA-256 `574F1281C21A2B80F49E38BC3F323DB46F3FD57C0E7A8E3A7A5F6E486EAFD552`，rawfile/`fixture_embedded.ets` 同步）；`cross-sdk-vectors.json` v5 不变（SHA-256 `B71508CC3A68C3DB7C6F25DCD723BD9A225BAFCFCB4A443D43D7E6DE1F69729C`）；`createCryptoCapabilityProbe` 模块内导出（`Index.ets` 导出保持 **152**），示例测试经包内子路径 `tkwf_sdk/src/main/ets/runtime/crypto` 导入验证 canIUse 缺失/抛异常→true+首次 warn 一次、false→false（相对路径被编译器 00309001 禁止）；HAP 0 ArkTS 错误 + Hypium **177/177**（6 套件）。
- **v4.10.180**：`tkwf_sdk` HAR **0.3.0** — Decimal 字符串线形态统一：`DecimalFieldOperators` 包装 `GraphQLRawLiteral('decimal', value)`（GraphQL 数字字面量构造期校验，输出无引号 token），`readDecimal`/`encodeDecimal` 仅接受严格十进制字符串（JSON number/bigint/`.5`/`12.`/`+1`/前导零 fail-loud）；IR `scalarWires`/`operatorFamily:"decimal"` 由 emitter 校验一致性；`scalar-vectors.json` 数字及宽松语法用例改 reject；共享夹具 `fixtureVersion:5`（`decimalFields` + 数值字符串响应）；F4 `AuthCrypto.capabilityProbe`/`canIUse('SystemCapability.Security.CryptoFramework')` 检查（不可用抛 `SERVICE_NOT_CONFIGURED`，不可调用探测时首次告警一次；注入 `TkwfCryptoApi` 绕过）。Hypium **176/176**（6 套件）。
- **v4.10.179**：`tkwf_sdk` HAR **0.2.1** — `EnumFieldOperators` 包装 `GraphQLRawLiteral('enum', ...)`，枚举过滤字段输出无引号 GraphQL 标识符，非法名构造期 `INVALID_ARGUMENT`；共享夹具 `fixtureVersion:4`（`enumFields`）与真实 HC 契约一致性测试；Hypium **164/164**。
- **v4.10.174**：`manifest.ets` 生成结构化 `TkwfContractManifest.restOperations: Record<string, TkwfRestOperationMeta>`（含生成接口 `TkwfRestBinding`/`TkwfRestOperationMeta`；IR `operations[].rest` 元数据；无 rest 为 `{}`；不改变 `Index.ets` 导出与 SDK 导出清单 152；`tkwf_sdk` 0.2.0 不变）。REST 运行期仍 fail-loud（P2；Dart 同步输出 `contract-manifest.json.restOperations`）。

## 目录结构

```text
tkwf-arkts-client/
├─ contracts/
│  ├─ error-codes.json
│  └─ merchant/{schema.graphql,api-contract.json,tkwf-codegen.json}
├─ fixtures/
│  ├─ merchant-contract.ir.json
│  ├─ cross-sdk-vectors.json
│  └─ scalar-vectors.json
├─ scripts/sync-sdk-exports.mjs    从 tkwf_sdk/Index.ets 生成/校验导出名 fixture（对拍 tkwf-tsclient）
├─ sync-fixtures.mjs               同步 rawfile 副本与 fixture_embedded.ets
├─ tkwf_sdk/                       运行时 HAR（version 0.5.0；不含测试/页面）
│  ├─ Index.ets                    唯一公共 barrel（显式 export）
│  ├─ oh-package.json5 / build-profile.json5 / hvigorfile.ts / src/main/module.json5
│  └─ src/main/ets/
│     ├─ generated/server_error_codes.ets   ← emit-arkts-error-codes 生成
│     └─ runtime/*.ets                      21 个运行时文件
└─ examples/merchant_app/          示例 App（Stage 模型）
   ├─ AppScope/、build-profile.json5、oh-package.json5、hvigor/
   └─ entry/
      ├─ build-profile.json5（targets: default + ohosTest）
      ├─ oh-package.json5（依赖本地 HAR `file:../../../tkwf_sdk`）
      ├─ src/main/ets/contract/*.ets         ← emit-arkts 生成 9 文件（入库，--check 门禁）
      ├─ src/main/ets/{entryability,pages}
      ├─ src/main/ets/common/                 DemoHostStore / DemoConfig / DemoHttpClient / DemoErrorPresenter
      ├─ src/main/resources/rawfile/*.json   ← sync-fixtures.mjs 生成
      ├─ src/test/List.test.ets              本地单测入口（hvigorw test）
      └─ src/ohosTest/
         ├─ module.json5                     ohosTest 外壳（hvigor CLI 必需）
         └─ ets/{support/*,test/*.test.ets}  7 套件：CrossSdkFixture / ScalarBoundary / QueryBuilderEnum / HostAndSession / GeneratedContract / DemoHttpClient / RestTransport
```

## 代码生成（只消费共享 IR）

生成器在 `tkwf-tsclient`（`tkwf-contract` CLI）。先在该仓构建：

```powershell
cd ..\tkwf-tsclient
npm run build
```

然后在本仓根目录执行（PowerShell）：

```powershell
$cli = "..\tkwf-tsclient\dist\cli\tkwf-contract.js"

# 1. 三件套 + config -> 共享 IR（入库 fixtures/merchant-contract.ir.json）
node $cli extract `
  --schema contracts/merchant/schema.graphql `
  --api-contract contracts/merchant/api-contract.json `
  --error-codes contracts/error-codes.json `
  --config contracts/merchant/tkwf-codegen.json `
  --domain merchant --out fixtures/merchant-contract.ir.json

# 2. IR -> 9 个契约文件（examples/merchant_app/entry/src/main/ets/contract）
node $cli emit-arkts --ir fixtures/merchant-contract.ir.json --out examples/merchant_app/entry/src/main/ets/contract

# 3. error-codes.json -> 运行时错误码常量
node $cli emit-arkts-error-codes --error-codes contracts/error-codes.json --out tkwf_sdk/src/main/ets/generated/server_error_codes.ets

# 漂移门禁（CI/提交前，逐字节比较）
node $cli extract --schema contracts/merchant/schema.graphql --api-contract contracts/merchant/api-contract.json --error-codes contracts/error-codes.json --config contracts/merchant/tkwf-codegen.json --domain merchant --out fixtures/merchant-contract.ir.json --check
node $cli emit-arkts --ir fixtures/merchant-contract.ir.json --out examples/merchant_app/entry/src/main/ets/contract --check
node $cli emit-arkts-error-codes --error-codes contracts/error-codes.json --out tkwf_sdk/src/main/ets/generated/server_error_codes.ets --check
```

- 生成物只依赖 `tkwf_sdk` 公共 barrel `Index.ets`（及同目录生成文件）；禁止手改，改契约源后重新生成。
- 契约源覆盖保留字/规范化/类型改名编译实证：`Error → ErrorModel`、`StoreInfoDto.type_`、`StringOperationFilterInput.in_`、`storeRankingView_aggregate → storeRankingViewAggregate`（见 `GeneratedContract.test.ets`）。
- `tkwf_sdk/Index.ets` 导出名与 `tkwf-tsclient/src/codegen/emit-arkts.ts` 的 `TKWFSDK_EXPORTED_NAMES` 通过 fixture 对拍：

```powershell
node scripts/sync-sdk-exports.mjs --check   # 默认对比 ..\tkwf-tsclient\test-fixtures\arkts\tkwf-sdk-exports.json
node scripts/sync-sdk-exports.mjs           # 重新生成该 fixture（需两仓并排）
```

`emit-arkts` / `emit-arkts-error-codes` 不接受 `--config`；所有 config 已由 `extract` 写入 IR（单一事实源）。`--check` 比较期望 9 文件的逐字节内容，并拒绝多余 `.ets`；写入模式仅清理带 `GENERATED — DO NOT EDIT. generator=tkwf_arkts_codegen` 标记的过期文件，外来 `.ets` 保留并报错退出。

## 示例 App（Demo UI）

`examples/merchant_app` 不只是编译样例，已提供可交互的 Stage 模型示例：

- **应用级 Host**：`EntryAbility` 创建 `TkwfHost`（`common/DemoHostStore.ets`），页面只订阅/退订，不在 `aboutToDisappear` dispose Host；`bootstrap()` 冷启动单飞。
- **离线可跑**：`common/DemoHttpClient.ets` 实现 `TkwfHttpClient`，只替换网络层，仍走真实 SDK 的 GraphQL 构建、变量编码、错误映射、重试/取消与事件解析。`common/DemoConfig.ets` 的 `useMockTransport` 改为 `false` 并设置 `endpoint` 即可切真实 WebApi。
- **演示面**：登录/登出（默认安全登录 Challenge→PBKDF2→HMAC，mock 已实现）、会话恢复、搜索防抖 + 取消、分页加载、QueryBuilder 排序分页、创建（幂等键）、401/429/校验/500 场景、`extensions.tkwf.events` 事件订阅、`DomainClientError` 按 code 展示。
- **已知限制（v4.10.180 已更新）**：Decimal 线形态已统一为字符串（服务端 `TkwfDecimalType` 输出字符串、输入 number/十进制字符串；REST 同步），ArkTS `DecimalFieldOperators` 输出无引号字面量、`readDecimal`/`encodeDecimal` 严格字符串+严格十进制语法；`salesAmount` 可在真实后端使用（示例仍可选留空）。枚举过滤已在 v4.10.179 修复。真机验证残项仍见 `docs/Arkts/` C-30。

## 本地验证（DevEco Studio 26.0.0 自带 CLI）

前提：DevEco Studio 26.0.0.865（hvigor 6.26.9 / ohpm 26.0.0.630 / node 24.14.1）；`DEVECO_SDK_HOME=F:\_Dev\DevEcoStudio\sdk`，并将 `tools\node`、`tools\ohpm\bin`、`tools\hvigor\bin` 加入 `PATH`。

> `devecocli build` 会拒绝 `examples/merchant_app` 对 `tkwf_sdk` 的 `file:../../../tkwf_sdk` 引用（提示 `Path escapes project root`）。本仓示例请在 `examples/merchant_app` 下直接使用 `hvigorw`（或 DevEco Studio 打开示例工程），不要用 `devecocli build`。

一键构建（推荐，自动设置 `DEVECO_SDK_HOME`/`PATH`）：

```powershell
pwsh scripts/build-example.ps1
```

或手动执行：

```powershell
cd examples\merchant_app
ohpm install --all
hvigorw assembleHap --mode module -p product=default -p module=entry@default -p buildMode=debug --no-daemon
hvigorw assembleHap --mode module -p product=default -p module=entry@ohosTest -p buildMode=debug --no-daemon
hvigorw test --mode module -p module=entry@default -p product=default -p buildMode=debug --no-daemon
```

查看结果：`examples/merchant_app/entry/.test/default/intermediates/test/coverage_data/test_result.txt` 中的 `Tests run:` 行。

当前本地验证结果（2026-12-22）：
- `entry` HAP：**BUILD SUCCESSFUL，0 ArkTS 错误**（17 个非错误警告：`storage.ets` 7 处 `Function may throw exceptions`、`crypto.ets` 10 处 syscap 提示）。
- `entry@ohosTest` HAP：**BUILD SUCCESSFUL，0 ArkTS 错误**（18 个警告 = 上述 17 处 + `FixtureSupport.ets` 1 处）。
- `hvigorw test`：**Tests run: 177, Failure: 0, Error: 0, Pass: 177, Ignore: 0**（6 套件，v4.10.181 实测；Previewer 本地单测对原生 Kit 做 automock，不能验证真机原生行为）。
- **模拟器走查（2026-12-22）**：HarmonyOS 6.1.1(24) tablet 上完成登录/分页/搜索/创建+事件/401/429/400/500/Asset 会话恢复（force-stop/relaunch 后仍登录）；证据见框架仓 `docs/Arkts/ArkTS鸿蒙示例-模拟器走查证据-2026-12-22.md`。模拟器可直接安装未签名 HAP；真机仍需签名。

## CI（公开仓）

`.github/workflows/ci.yml` 在 ubuntu runner 上做无 DevEco 的契约门禁：

- 检出 `LoongBa/tkwf-tsclient` 并构建 `tkwf-contract` CLI（Node 24）；
- `extract --check`（契约三件套 + 配置 → `fixtures/merchant-contract.ir.json` 逐字节一致）；
- `emit-arkts --check`（9 个契约文件与 IR 一致、拒绝多余 `.ets`）；
- `emit-arkts-error-codes --check`（`server_error_codes.ets` 与 `contracts/error-codes.json` 一致）；
- `scripts/sync-sdk-exports.mjs --check`（SDK 导出名与 `tkwf-tsclient` fixture 对拍）；
- `node sync-fixtures.mjs` 后检查 rawfile/`fixture_embedded.ets` 无差异，以及全仓 UTF-8 无 BOM / LF 编码门禁。

DevEco 编译（`entry`/`entry@ohosTest` HAP）与 Hypium/`onDeviceTest` 需要 HarmonyOS 工具链/设备，仍在本地或专用 runner 验证（见上节与 C-30）。

`synchronize fixtures`：修改 `fixtures/*.json` 后在本仓根执行 `node sync-fixtures.mjs`（生成 rawfile 副本与 `fixture_embedded.ets` 本地回退）。

## v4.10.172（Dart/TS/ArkTS 一致性套件 v2）

- `cross-sdk-vectors.json` 升 **`fixtureVersion: 2`**（与 `tkwf-tsclient`/`tkwf-dart-client` 字节一致）：新增 `events`（parse 6 + bus 2 向量；data 缺失/null 归一 `{}`、空事件名 emit no-op、handler 异常隔离/退订）与 `retry`（13 条统一决策矩阵）；三端 runner 断言版本。
- `tkwf_sdk` HAR **0.2.0**：`events.ets` 解析缺省/null `data` 归一为空 JSON 对象 `{}`（旧为 `null`；`RpcEventData.data` 类型仍为 `Object | null`）；空事件名 `emit` 保持 no-op；重试排除集与 TS/Dart 统一为 `RATE_LIMITED/INVALID_ARGUMENT/CANCELLED/TIMEOUT`（优先于显式 `retryOn`）；PKCE 拒绝采样三端一致。
- 开放业务码（消费方 `tkwf-codegen.json.errorCodes` 非空时）：`manifest.ets` 生成 `TkwfContractErrorCodes`（lowerCamel 静态只读 + `all`，code ASCII 升序）并由 `Index.ets` 导出；无声明时不输出、既有 9 文件产物字节不变；`extract` 严格校验 SCREAMING_SNAKE/≤128/唯一/不得复用框架或客户端规范码并校验源 `error-codes.json` 内部重复，派生名/保留字/固定成员（`all`/`serverCodeMap` 与 Function·Object 内置成员 `constructor/prototype/name/length/caller/arguments` 等）/顶层名冲突 fail-loud；消费方开放码生成物由 `tkwf-tsclient` 测试以严格 `tsc` 编译验证。
- 生成器版本串保持 `tkwf_arkts_codegen v0.1.0`（溯源由 `schemaHash`/`contractHash` 承担，ADR157）；契约 `--check`、导出名对拍（152）、fixture 同步与编码门禁保持。

## v4.10.173（统一 CallOptions；ArkTS 为语义基线）

- `cross-sdk-vectors.json` 升 **`fixtureVersion: 3`**（与 `tkwf-tsclient`/`tkwf-dart-client` 字节一致）：新增 `callOptions`（timeout 校验/租户三态/取消与超时 first-wins/退避期间超时或取消向量）与 `retry` 的 direct `idempotencyKey` 向量；rawfile/`fixture_embedded.ets` 已同步。
- `tkwf_sdk` **0.2.0 保持不 bump**（`tkwf_sdk/src` 零改动；本迭代仅测试/fixture/README 变更）；`TkwfCallOptions` 既有的 `timeoutMs`/`cancelToken`/`tenantId`/`idempotencyKey` 语义经共享 fixture 补齐回归。
- 新增 `CountingCancelToken` 清理断言（成功/超时后 `onCancel` 活动监听归零）；`hvigorw test` **144/144**、契约三条 `--check` 与导出名 152 仍通过。

## v4.10.179（枚举字面量修复与共享夹具 v4）

- `cross-sdk-vectors.json` 升 **`fixtureVersion: 4`**（与 `tkwf-tsclient`/`tkwf-dart-client` 字节一致）：`queryBuilder` 新增 `enumFields: ["status"]`；`full chain` 与 `count mode` 枚举期望改为无引号 `Active`；新增 `enum in list`（`in: [Active, Pending]`）、非法枚举名 `Bad-Name`（`expectedError.code = INVALID_ARGUMENT`，where 构造期抛出）与普通字符串 `userName.eq("Active")` 仍加引号三个用例；rawfile/`fixture_embedded.ets` 已同步。
- `tkwf_sdk` **0.2.1**：`query_builder_types.ets` 新增**非公开**导出类 `GraphQLRawLiteral`（仅模块内相对导入，`Index.ets` 导出保持 152 项）；`EnumFieldOperators.eq/neq/inList/notInList` 包装原始字面量并在构造期按 GraphQL Name `^[_A-Za-z][_0-9A-Za-z]*$` 校验，非法立即抛 `DomainClientError(INVALID_ARGUMENT)`；`toHCWhereCondition`/`formatScalar` 在对象递归前识别原始字面量、按 `kind` 二次校验（未知 `kind` fail-loud，不落 `String(value)` 兜底）并输出无引号 token；普通 `StringFieldOperators` 仍加引号；`cloneBuilder` 深拷贝保留原始字面量。
- 示例测试：`FixtureSupport` 解析 `queryBuilder.enumFields` 并在 `filterForStep(step, enumFields, decimalFields)` 对枚举字段走公开导出的 `EnumFieldOperators<FixtureEntity, string>`；`CrossSdkFixture` 的 `expectedError` 分支支持任意同步步骤（where 构造期错误捕获并校验 code）；新增 `QueryBuilderEnum.test.ets`（12 项）；`hvigorw test` **164/164**；契约 `emit-arkts --check`（9 文件）与 `sync-sdk-exports --check`（152）通过。

## v4.10.180（Decimal 标量字符串线形态 + F4 AuthCrypto 能力检查）

- `cross-sdk-vectors.json` 升 **`fixtureVersion: 5`**（与 `tkwf-tsclient`/`tkwf-dart-client` 字节一致）：`queryBuilder` 新增 `decimalFields: ["amount"]`；`amount gt "100"` 期望无引号 `amount: { gt: 100 }`；新增非法 Decimal 字面量 `"12."` → `INVALID_ARGUMENT`；分页响应 `amount` 改为字符串 `"12.5"`；rawfile/`fixture_embedded.ets` 已同步。
- `tkwf_sdk` **0.3.0**：`DecimalFieldOperators` 包装 `GraphQLRawLiteral('decimal', validated)`（GraphQL 数字语法构造期校验、输出无引号；in/nin 逐项校验）；`readDecimal`/`encodeDecimal` 仅接受严格十进制字符串（JSON number/bigint/`.5`/`12.`/`+1`/前导零 fail-loud）；IR `scalarWires`/`operatorFamily:"decimal"` 由 emitter 校验，`scalar-vectors.json` 数字及宽松语法用例改 reject；`FixtureSupport` 新增 `decimalFields` typed 路径；`AuthCrypto.capabilityProbe`（默认 `canIUse('SystemCapability.Security.CryptoFramework')`，不可调用/异常首次告警一次并返回 true），`pbkdf2/hmac/randomSalt/randomCodeVerifier` 入口检查，不可用抛 `DomainClientError(SERVICE_NOT_CONFIGURED)`；注入 `TkwfCryptoApi` 绕过。
- 契约重抽取/重生成（`fixtures/merchant-contract.ir.json` 增 `scalarWires`、Decimal 字段 `operatorFamily:"decimal"`；9 文件契约 `--check` 一致）；Hypium **176/176**（6 套件，含 Decimal 字面量/非法值/数字操作符回归与 F4 测试）。

## 已知边界（不承诺）

- **首切片 GraphQL-only**：REST/外部 IdP/上传/多通道事件未实现且 fail-loud（P2 能力补齐）；`tkwf_sdk` 不依赖 UI/页面，无 `Use<T>()`/Proxy/Zone；调用上下文显式 `TkwfCallOptions` 末参。
- **ArkTS emitter 不支持构造（生成期 fatal）**：union、interface、`implements`、`@OneOf`、嵌套列表（深度 > 1）、非字符串/空/重复枚举成员、无映射标量、input/output 类型错位、queryable 实体缺失/字段错配、`toEntity`/`toDto`/`applyToEntity` 出现在 queryable、未知 `config.scalars` token、Args/服务/顶层名冲突等；详见 D07E 与 `v4.10.170` 方案 F1–F12。
- **`callOperationWithEncoder`**：服务参数编码失败归一为 `DomainClientError(INVALID_ARGUMENT)`（`Invalid "<field>" arguments: ...`）并经 `dispatchError`；解码失败由 `callOperation` 归一（`Invalid "<field>" response: ...`）。
- **错误码 `serverCodeMap`**：`clientOnly` 条目（如 `NETWORK_ERROR`）保留静态常量与 `all`，但不进 `serverCodeMap`（与 Dart/TS 对齐）。
- **跨端差异**：Decimal 已在 v4.10.180 三端统一为 `DecimalFieldOperators`（string 入参、无引号字面量、IR `scalarWires` 校验），DTO 统一 `string`；`Long` 仍为 ArkTS `LongFieldOperators(bigint)` vs TS `number`/Dart `int`；`TIMEOUT` 等重试排除差异见 `_TKWF/docs/D07E` §8.3 与 `docs/G07G`。
- **真机/模拟器验证待办（C-30）**：`AssetSessionStorage` 真实读写（`24000002`/`24000003`）、`PreferencesStorage`、`HarmonyHttpClient` 生命周期与网络错误码、PBKDF2/HMAC 真机结果与主线程耗时、U7 真机复核、`onDeviceTest` 仪器测试、示例页真机走查（本机无设备/模拟器镜像，`hdc list targets` 为空）。
- **其他**：无 ViewModel 生成（C-28）；无独立 mock 包；`Any/JSON` 若含超出安全整数的整数会被 `PARSE_AS_BIGINT` 解析成 `bigint` 并被 `readAnyJson/encodeAnyJson` 拒绝（`INVALID_ARGUMENT`），服务端应避免在 `Any` 中放超大整数或改用字符串；`Decimal` 服务端线形态已由 v4.10.180（ADR162）统一字符串并四端对齐。DevEco 编译与真机仪器测试（`onDeviceTest`）不在 ubuntu CI 范围（C-30），CI 只覆盖契约漂移/导出名对拍/fixture/编码门禁。
- **迁移**：原样本 `_TKWF/docs/samples/arkts-sdk/` 代码已迁移到本仓（路径映射见 `_TKWF/docs/samples/arkts-sdk/README.md`）。
