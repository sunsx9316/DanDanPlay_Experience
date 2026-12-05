# macOS 内置 BT 内核（librqbit 进程内 + 独立 SPM 包）设计

> 状态：**已撤回内置内核**（2026-11-21 晚）。App 恢复为仅使用外部 Transmission；新增 Transmission RPC 自动配置与手动引导。内置 librqbit/AniXBTKit 代码与 SPM 依赖已从主工程删除，`~/Dev/AniXBTKit` 仓库仅保留作历史参考。
> 范围：仅 macOS 下载中心；iOS / tvOS 代码与行为不变。
> 背景：上一版下载中心把 BT 交给外部 `transmission-daemon`，用户必须另装一个 App 并手动开启 RPC。实际使用被反馈为“一个 App 依赖另一个 App，很奇怪”。本设计把 BT 内核做成 App 自带的进程内库。

## 1. 目标与非目标

目标：

- 默认使用外部 Transmission（与旧版行为一致）；内置 librqbit 保留为可选实验项。
- 尽力自动开启 Transmission RPC；沙盒无法写入时给出明确步骤和可复制命令。
- 不再要求用户打开另一个 App 的配置，不再出现 `brew install transmission` 引导。
- BT 内核运行在 App 进程内，不启动子进程、不监听额外 HTTP 端口、不需要 sandbox 授权继承。
- 外部 Transmission（含远程 daemon）保留为高级选项，现有能力不退化。
- AniXPlayer 工程不依赖 Rust/cargo 等额外工具链：内核以预编译 XCFramework 经 SPM 引入。

非目标：

- 不内嵌 GPL 代码（libtransmission 排除），不改变 App 的 MIT 许可。
- 不做 App 退出后的后台 BT 下载（与现状一致）。
- 不做边下边播、RSS 规则增强、做种策略编排。
- 不改 iOS / tvOS，不动共享 `Share/` 的默认行为。
- 不把整个 App 改为 GPL。

## 2. 现状与约束

现状（`Mac/AniXPlayer/Features/Download/`）：

- `DownloadEngine` 协议：`add/start/pause/stop/remove/refresh`；`setFilesWanted/setFilePriority` 挂在 `TransmissionRPCEngine` 上，由 `DownloadManager` 直接调用。
- `DownloadManager.btEngine` 是具体类型 `TransmissionRPCEngine`；`btState` 表示可用性。
- 设置存 `UserDefaults` + RPC 密码进 Keychain；`DownloadStore`（SQLite）持久化任务，BT 任务的 `engineTaskID` 是 info hash（小写）。
- 任务去重键：magnet 用 btih，已接管任务用 `engineTaskID` 的 info hash。
- 分发：直接分发 DMG；Mac target 开启 App Sandbox（`ENABLE_APP_SANDBOX = YES`），entitlements 含 `files.downloads.read-write`、`files.user-selected.read-write`、`network.client/server`。
- 因此：**不能把第三方 BT 引擎作为子进程**——子进程会继承沙箱，但用户通过 NSOpenPanel 授予的 security-scoped 访问无法可靠传递；进程内库没有这个问题。

内核选型（已核实）：

- `librqbit` 9.1.0，Apache-2.0；DHT/PEX/LSD/uTP/私有种（BEP-27）、顺序下载、wanted/unwanted 文件选择、全局限速、HTTP API、持久化与 fastresume 均有。
- 缺口：没有单文件低/普通/高优先级，没有做种分享率上限。
- 参考实现：`neotorrent`（MIT）已用 `librqbit` + UniFFI 在 macOS 跑通，可作为 FFI 与打包模板。
- 已否决：libtransmission（GPL，与 MIT 冲突）；libtorrent（BSD，能力最全但 C++/Boost 构建重，本轮先不引入）；sidecar（沙箱授权问题）。

## 3. 架构

```text
AniXPlayer（单进程）
├── DownloadManager
│   ├── HTTPDownloadEngine
│   └── BTEngineRouter              // 依设置选后端
│       ├── RqbitDownloadEngine     // 默认：进程内 librqbit（经 SPM 包）
│       └── TransmissionRPCEngine   // 高级：外部/远程 daemon
└── AniXBT（SPM 包，静态链接）
    ├── BTSession / BTConfig / BTSnapshot …（Swift API）
    ├── UniFFI 生成的绑定
    └── AnixBTFFI.xcframework（Rust staticlib，arm64 + x86_64）
```

所有 BT 调用都在 App 进程内完成；没有 HTTP RPC、端口、token 或子进程。

## 4. 独立 SPM 包：AniXBTKit

位置：独立 git 仓库（`~/Dev/AniXBTKit`），AniXPlayer 通过本地 path / 私有 URL 依赖。

```text
AniXBTKit/
├── Package.swift                 // platforms: .macOS(.v12)
├── Artifacts/
│   └── AnixBTFFI.xcframework     // 预编译 universal 静态库 + 头 + modulemap（随包提交）
├── Sources/AniXBT/               // UniFFI 生成的 Swift + 手写包装
├── core/                         // Rust workspace（仅重建内核时需要 cargo）
│   ├── Cargo.toml                // librqbit 9.1.0，Cargo.lock 提交
│   ├── rust-toolchain.toml
│   └── crates/anixbt-ffi/        // staticlib + cdylib，UniFFI 导出
├── scripts/build-xcframework.sh
├── Tests/AniXBTKitTests/
├── LICENSE / NOTICE              // 包 MIT；librqbit Apache-2.0
└── .github/workflows/release.yml // 打 tag 构建 XCFramework
```

### 4.1 Swift API（手写包装，对 App 稳定）

```swift
public final class BTSession {
    public init(config: BTConfig) async throws
    public func add(_ source: BTSource, to folder: URL?) async throws -> BTHandle
    public func snapshot() async throws -> [BTSnapshot]
    public func snapshots() async -> [BTSnapshot]          // 不抛错的便利入口
    public func pause(hash: String) async throws
    public func resume(hash: String) async throws
    public func remove(hash: String, deleteFiles: Bool) async throws
    public func setOnlyFiles(hash: String, indices: [Int]) async throws
    public func setRateLimits(downloadBps: Int?, uploadBps: Int?) async throws
    public func listenPort() -> UInt16?
    public func shutdown() async
}

public struct BTConfig {
    public var stateDirectory: URL
    public var downloadDirectory: URL
    public var downloadLimitBps: Int?
    public var uploadLimitBps: Int?
    public var listenPort: Int?      // nil = 自动选端口
    public var enableDHT: Bool
    public var enableLSD: Bool
    public var restorePaused: Bool   // 默认 true：恢复的任务先暂停
}

public enum BTState { case initializing, downloading, seeding, paused, error }
public struct BTSnapshot { hash, name, state, progress, downloaded, uploaded,
                           total, downloadBps, uploadBps, etaSeconds, error,
                           files:[BTFile] }
public struct BTFile { index, path, length, downloaded, included }
public enum BTSource { case magnet(String), torrentURL(URL), torrentFile(URL), bytes(Data) }
public struct BTHandle { hash: String, alreadyManaged: Bool, name: String? }
```

- Rust 内用全局 tokio runtime + `librqbit::Session`；`snapshot()` 为同步遍历，开销小，供 1–2 秒轮询。
- 限速变更直接写 `session.ratelimits.set_download_bps/set_upload_bps`（librqbit 9 支持运行期生效），不重建 session；非零下限 16 KiB/s（低于此值 librqbit 的 16 KiB 配额会让 peer 饿死）。
- 磁力添加默认 45 秒超时；`to:` 是**该任务的独立目录**（librqbit 不追加种子名），调用方必须为每个任务分配独立目录。
- `restorePaused` 默认 true：App 完成文件授权/启动对账后再 `resume`。
- 错误映射为 `BTError`（invalid source / session / io / cancelled），不含敏感信息。
- `shutdown()` 在 App 退出时调用，停止 DHT 与磁盘任务。

### 4.2 构建与分发

- `scripts/build-xcframework.sh`：
  1. `cargo build --release --locked` 分别编 `aarch64-apple-darwin`、`x86_64-apple-darwin`（`MACOSX_DEPLOYMENT_TARGET=12.0`）；
  2. `lipo` 合并 `libanixbt.a`；
  3. 用 cdylib 跑 `uniffi-bindgen generate --language swift`，产出 Swift、头文件、modulemap；
  4. 生成 `AnixBTFFI.xcframework`（单个 universal slice）。
- XCFramework 以**动态 Framework**（`anixbtFFI.framework`）形式随包提交，`Package.swift` 用 `.binaryTarget(path:)`：AniX 侧无需网络、无需校验和、无需 Rust。
  - 必须用动态库而不是静态库：App 内的 VLCKit 也导出了 `clock_gettime` 兼容实现，静态链接时 Rust/tokio 会被绑定到它并崩溃；动态库按自己的 two-level namespace 绑定 libSystem。
- 升级 librqbit：改 `Cargo.toml`、重跑脚本、提交新产物；版本记录在包 tag 与 `CHANGELOG`。
- 许可：librqbit Apache-2.0（附 NOTICE 与许可证）；借鉴 neotorrent 的 MIT 代码保留版权声明。

### 4.3 包内测试

- Rust 单测：magnet/种子解析、错误映射、状态映射。
- Swift 测试：起真实 session（`--disable-dht` 或本地 fixture），添加本地小种子、暂停/继续、`setOnlyFiles`、删除；断言 snapshot 字段。
- 不依赖公网；网络冒烟放到 App 的 L2 手工验证。

## 5. App 集成

新增/改动（`Mac/AniXPlayer/Features/Download/`）：

- `RqbitDownloadEngine.swift`：实现 `DownloadEngine`，内部持有 `BTSession`，把 `BTSnapshot` 映射为 `DownloadTaskUpdate`。
- `BTEngineRouter.swift`：`btEngine` 改为路由，按 `preferences.btEngineMode`（`builtin` / `external`）分发；暴露 `checkAvailability/add/start/pause/stop/remove/refresh/setFilesWanted/setFilePriority`。
- `DownloadPreferences`：新增 `btEngineMode`（新安装默认 `builtin`）、`pauseAfterCompletion`（默认开）、`btSwitchedToBuiltinNoticeShown`。
- 端口/监听：BT 监听端口自动选空闲端口，避开本机其它客户端默认端口；DHT/LSD 默认开启，可被设置关闭（后续）。
- 沙箱：任务运行期间持有 `startAccessingSecurityScopedResource`（由 `DownloadManager` 现有目录解析路径负责），完成/暂停/删除后释放。

### 5.1 状态模型

新增 `DownloadTaskStatus.seeding`（DB 存字符串，无需迁移）：

- `downloading → seeding`：`snapshot` 显示 `finished == true` 且未暂停。
- `seeding → paused/completed/failed`：用户暂停、自动暂停、出错。
- `canPause`、`canStop` 为 true；`canStart` 为 false；`isActive` 保持只含 `queued/downloading`，轮询单独包含 `seeding`。
- `apply()`：`.seeding` 保留上传速度显示；只有 `.completed` 继续强制清零速度。
- 通知：进入 `.seeding`（或自动暂停后的 `.completed`）发一次“下载完成”。

### 5.2 完成与做种

- `pauseAfterCompletion == true`（默认）：发现 `finished` → 调用 `pause` → 状态置 `.completed`。
- 关闭：进入 `.seeding`，显示上传速度，用户可手动暂停/删除。

### 5.3 UI

- 设置 → BT：新增“BT 内核：内置（推荐）/ 外部 Transmission”。
  - 内置：隐藏 RPC 地址/端口/账号/密码/HTTPS/测试连接、分享率、远程路径映射、顺序下载开关；保留上传/下载限速与“完成后自动暂停”。
  - 外部：保持现状全部字段。
- 文件详情：内置模式隐藏优先级下拉，保留勾选；外部模式不变。
- 横幅：内置内核不再提示安装；仅在启动失败时出现“重试 / 查看日志 / 切换外部内核”。
- 添加 sheet 文案：磁力/种子由内置内核处理；可在设置切换外部 Transmission。

### 5.4 迁移

- 已有安装（检测到历史 BT 任务或已配置 RPC）默认保持 `external`，下载中心显示一次性提示“内置 BT 内核已可用，可切换”，用户确认后切换。
- 切换前：若外部 daemon 可达，读取其任务列表；对与 App 中重叠且仍在活动的任务，先调用 `torrent-stop`（用户确认后），再挂到内置引擎，避免两个客户端同时写同一批文件。
- 已暂停/停止的旧任务在点“继续”时才重建；重建使用 `overwrite=true`，由 rqbit 校验并续传已有文件。
- 首次切换提示一次“旧任务会重新校验本地文件；做种统计不迁移”。
- 不删除 Transmission 中的任务与文件。

### 5.5 启动对账

- `BTSession` 启动后、首次轮询前枚举全部任务：
  - App 中不存在对应记录、或任务不处于 `downloading/queued/seeding` → `pause`；
  - `pauseAfterCompletion` 开启时，`finished` 的任务 → `pause` 并把 App 状态置 `.completed`；
  - 之后才开放轮询，避免上次会话完成的任务在后台无限做种。

## 6. 失败与降级

| 场景 | 行为 |
|---|---|
| 内置内核初始化失败 | `btState = .error`；横幅提示重试/切外部；HTTP 下载照常 |
| 任务持久化丢失 | `refresh` 发现缺失，进行中的任务用 `overwrite` 重新添加 |
| 外置 daemon 不可达 | 外部模式下保持现状提示 |
| 限速变更 | 直接更新运行中的 `session.ratelimits`，任务不中断 |
| librqbit panic | FFI 边界 `catch_unwind`；仍可能导致 App 退出，作为已知风险 |

## 7. 测试策略

- 包内：Rust 单测 + Swift 集成测试（本地种子、无公网）。
- App 单元测试（`AniXPlayerTests`，无宿主）：
  - 快照 → `DownloadTaskUpdate` 映射；状态/进度/速度/ETA/每文件进度。
  - `BTEngineRouter` 模式切换；`setFilePriority` 在内置模式为 no-op 且不改 UI。
  - `.seeding` 状态迁移、自动暂停、启动对账、迁移判定。
- L2 冒烟：真实磁力下载到临时目录，验证进度、暂停/继续、删除（含文件）、退出后无残留进程/端口。
- 回归：`bash scripts/test-mac.sh`、`bash scripts/build-all-platforms.sh`。

## 8. 风险与未决

- 缺失单文件优先级与分享率：已确认接受降级，用“完成后自动暂停”补位；UI 在内置模式隐藏。
- App 体积增加约 15–25 MB（静态链接 + 去符号）；接受。
- Rust panic 与 FFI 维护成本：边界兜底 + 包内测试；升级内核需要重编并回归。
- 未来若需要优先级/分享率，可在同一包内换成 libtorrent（BSD），App 侧 API 不变。
- 包仓库体积随 XCFramework 增长（约 20–30 MB/版本）；接受，换取 AniX 完全离线可构建。
