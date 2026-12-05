> 历史计划（2026-11-21 已撤回内置内核，仅作记录）。

# AniXBTKit（librqbit SPM 包）Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 构建一个独立的 SwiftPM 包 `AniXBTKit`，把 librqbit 9.1.0 以预编译 universal 静态 XCFramework 的形式导出为 Swift API，主工程只依赖 SPM、不需要 Rust 工具链。

**Architecture:** Rust crate `anixbt-ffi` 包装 `librqbit::Session`，通过 UniFFI 生成 Swift 绑定；构建脚本双架构编译、`lipo` 合并、生成 `AnixBTFFI.xcframework`；`Package.swift` 用 `.binaryTarget(path:)` 引用该产物，`Sources/AniXBT` 提供稳定的 Swift API。内核完全在进程内，无子进程、无 HTTP。

**Tech Stack:** Rust 1.99 / librqbit 9.1.0 / UniFFI 0.28 / tokio / SwiftPM / XCFramework（static）/ XCTest。

**Spec:** `docs/superpowers/specs/2026-11-21-macos-builtin-bt-engine-design.md`

## Global Constraints

- 目标平台：macOS 12.0+，产物必须同时包含 `arm64` 与 `x86_64`。
- 内核依赖：`librqbit = "9.1.0"`（Apache-2.0），`uniffi = "0.28"`；`Cargo.lock` 必须提交。
- 不启动任何子进程、不监听 HTTP 端口；所有工作在 App 进程内。
- 主工程构建时不得调用 `cargo`/`rustc`；XCFramework 随包仓库提交。
- 包许可 MIT；必须包含 librqbit 的 Apache-2.0 `NOTICE` 与许可证原文；借鉴的 MIT 代码保留原版权声明。
- 包仓库路径：`/Users/jimhuang/Dev/AniXBTKit`（独立 git 仓库）。
- 下载目录与状态目录由调用方传入；包不自行选择路径。
- 限速 `0` 或 `nil` 表示不限速；负数视为无效参数并报错。

## Review Focus

- 目标下载目录不可写或不存在时，`add` 必须返回明确错误而不是 panic 或静默成功。
- 状态目录 JSON 损坏时，session 仍要能启动（隔离损坏文件后按空状态继续）。
- 删除文件只能删除该任务输出目录内的内容，不能波及同目录其它文件。
- 重启后持久化的任务必须自动恢复且可被 `snapshot()` 看到，不能把上次完成的任务永久留在做种状态。
- 限速边界（0 / nil / 超小值）不能让连接饿死或 panic。

---

### Task 1: 仓库骨架与 Rust session 冒烟

**Files:**
- Create: `/Users/jimhuang/Dev/AniXBTKit/.gitignore`
- Create: `/Users/jimhuang/Dev/AniXBTKit/README.md`
- Create: `/Users/jimhuang/Dev/AniXBTKit/LICENSE`（MIT，版权人 jimHuang，年份 2026）
- Create: `/Users/jimhuang/Dev/AniXBTKit/NOTICE`
- Create: `/Users/jimhuang/Dev/AniXBTKit/rust-toolchain.toml`
- Create: `/Users/jimhuang/Dev/AniXBTKit/core/Cargo.toml`
- Create: `/Users/jimhuang/Dev/AniXBTKit/core/crates/anixbt-ffi/Cargo.toml`
- Create: `/Users/jimhuang/Dev/AniXBTKit/core/crates/anixbt-ffi/src/lib.rs`
- Create: `/Users/jimhuang/Dev/AniXBTKit/core/crates/anixbt-ffi/src/session.rs`
- Test: 同文件 `#[cfg(test)]` 模块

**Interfaces:**
- Consumes: 无
- Produces:
  - crate `anixbt-ffi`，lib 名 `anixbt`，`crate-type = ["staticlib", "cdylib"]`
  - `pub struct SessionConfig { pub download_dir: PathBuf, pub state_dir: PathBuf, pub listen_port: Option<u16>, pub enable_dht: bool, pub enable_lsd: bool, pub download_limit_bps: Option<u32>, pub upload_limit_bps: Option<u32> }`
  - `pub async fn start_session(config: SessionConfig) -> anyhow::Result<Arc<librqbit::Session>>`
  - `pub async fn shutdown_session(session: Arc<librqbit::Session>)`

- [ ] **Step 1: 初始化仓库与 Cargo workspace**

`git init`；`.gitignore` 至少包含 `core/target/`、`build/`、`.build/`、`.DS_Store`、`*.xcuserstate`。`rust-toolchain.toml` 固定 `channel = "1.99.1"`、`targets = ["aarch64-apple-darwin", "x86_64-apple-darwin"]`。

`core/Cargo.toml`：

```toml
[workspace]
resolver = "2"
members = ["crates/anixbt-ffi"]

[workspace.package]
edition = "2021"
version = "0.1.0"
license = "MIT"

[workspace.dependencies]
librqbit = "9.1.0"
tokio = { version = "1", features = ["rt-multi-thread", "macros", "time"] }
anyhow = "1"
uniffi = "0.28"
thiserror = "2"

[profile.release]
lto = true
codegen-units = 1
strip = true

[profile.release.build-override]
strip = false
```

`core/crates/anixbt-ffi/Cargo.toml`：

```toml
[package]
name = "anixbt-ffi"
version.workspace = true
edition.workspace = true
license.workspace = true

[lib]
name = "anixbt"
crate-type = ["staticlib", "cdylib"]

[dependencies]
librqbit.workspace = true
tokio.workspace = true
anyhow.workspace = true
uniffi.workspace = true
thiserror.workspace = true
```

- [ ] **Step 2: 写失败的 session 冒烟测试**

在 `session.rs` 写：

```rust
#[tokio::test]
async fn starts_and_stops_session() {
    let dir = tempfile::tempdir().unwrap();
    let config = SessionConfig {
        download_dir: dir.path().join("dl"),
        state_dir: dir.path().join("state"),
        listen_port: None,
        enable_dht: false,
        enable_lsd: false,
        download_limit_bps: None,
        upload_limit_bps: None,
    };
    let session = start_session(config).await.unwrap();
    assert_eq!(session.with_torrents(|it| it.count()), 0);
    shutdown_session(session).await;
}
```

`tempfile` 只加到 `[dev-dependencies]`。

- [ ] **Step 3: 运行测试确认失败**

Run: `cargo test --manifest-path /Users/jimhuang/Dev/AniXBTKit/core/Cargo.toml`
Expected: 编译失败，`SessionConfig` / `start_session` 未定义。

- [ ] **Step 4: 实现 `start_session` / `shutdown_session`**

实现要点（签名已给出）：
- `std::fs::create_dir_all(state_dir)` 与 `download_dir`。
- `librqbit::try_increase_nofile_limit()` 失败只记录，不中断。
- `SessionOptions { fastresume: true, persistence: Some(SessionPersistenceConfig::Json { folder: Some(state_dir) }), dht: (!enable_dht).then(..)/None, disable_local_service_discovery: !enable_lsd, listen: listen_port.map(..), ratelimits: LimitsConfig { download_bps, upload_bps }, ..Default::default() }`；字段名以 docs.rs 9.1.0 为准。
- 状态目录里的 JSON 无法解析时，先重命名为 `*.corrupt-<timestamp>` 再重试一次；仍失败则返回错误。
- `shutdown_session` 调用 `session.stop().await`，可重复调用。

- [ ] **Step 5: 让测试通过**

Run: `cargo test --manifest-path /Users/jimhuang/Dev/AniXBTKit/core/Cargo.toml`
Expected: `starts_and_stops_session ... ok`。

- [ ] **Step 6: 提交**

```bash
cd /Users/jimhuang/Dev/AniXBTKit
git add -A
git commit -m "chore: scaffold anixbt-ffi with librqbit session"
```

---

### Task 2: UniFFI 导出与会话 API

**Files:**
- Create: `core/crates/anixbt-ffi/src/models.rs`
- Create: `core/crates/anixbt-ffi/src/ffi.rs`
- Create: `core/crates/anixbt-ffi/src/bin/uniffi-bindgen.rs`
- Modify: `core/crates/anixbt-ffi/src/lib.rs`
- Test: `core/crates/anixbt-ffi/src/models.rs` 内 `#[cfg(test)]`

**Interfaces:**
- Consumes: Task 1 的 `start_session` / `shutdown_session`
- Produces（UniFFI，名字即 Swift 名字）：
  - `Record BTConfig { download_directory: String, state_directory: String, download_limit_bps: Option<u32>, upload_limit_bps: Option<u32>, listen_port: Option<u16>, enable_dht: bool, enable_lsd: bool }`
  - `Enum BTState { Initializing, Downloading, Seeding, Paused, Error }`
  - `Record BTFile { index: u32, path: String, length: u64, downloaded: u64, included: bool }`
  - `Record BTSnapshot { hash: String, name: Option<String>, state: BTState, progress: f64, downloaded_bytes: u64, uploaded_bytes: u64, total_bytes: u64, download_bps: u64, upload_bps: u64, eta_seconds: Option<u64>, error: Option<String>, files: Vec<BTFile> }`
  - `Record BTHandle { hash: String, name: Option<String>, already_managed: bool }`
  - `Enum BTSource { Magnet(String), TorrentUrl(String), TorrentFile(String), Bytes(Vec<u8>) }`
  - `Enum BTError { InvalidSource(String), Session(String), NotFound(String), Io(String) }`（`#[uniffi(flat_error)]`）
  - `Object BTSession`：
    - `#[uniffi::constructor] async fn new(config: BTConfig) -> Result<Arc<Self>, BTError>`
    - `async fn add(&self, source: BTSource, output_folder: Option<String>) -> Result<BTHandle, BTError>`
    - `async fn snapshot(&self) -> Result<Vec<BTSnapshot>, BTError>`
    - `async fn pause(&self, hash: String) -> Result<(), BTError>`
    - `async fn resume(&self, hash: String) -> Result<(), BTError>`
    - `async fn remove(&self, hash: String, delete_files: bool) -> Result<(), BTError>`
    - `async fn set_only_files(&self, hash: String, indices: Vec<u32>) -> Result<(), BTError>`
    - `async fn update_limits(&self, download_bps: Option<u32>, upload_bps: Option<u32>) -> Result<(), BTError>`
    - `async fn shutdown(&self)`

- [ ] **Step 1: 写失败的映射测试**

```rust
#[test]
fn maps_finished_live_to_seeding() {
    use librqbit::TorrentStatsState;
    assert_eq!(map_state(TorrentStatsState::Live, true), BTState::Seeding);
    assert_eq!(map_state(TorrentStatsState::Live, false), BTState::Downloading);
    assert_eq!(map_state(TorrentStatsState::Paused, true), BTState::Paused);
    assert_eq!(map_state(TorrentStatsState::Initializing, false), BTState::Initializing);
    assert_eq!(map_state(TorrentStatsState::Error, false), BTState::Error);
}
```

注：`TorrentStatsState` 的实际变体以 docs.rs 9.1.0 为准；若没有 `Error` 变体，测试改为真实存在的三个变体 + `stats.error.is_some()` 判定。

- [ ] **Step 2: 运行测试确认失败**

Run: `cargo test -p anixbt-ffi maps_finished_live_to_seeding`
Expected: 编译失败，`map_state` 未定义。

- [ ] **Step 3: 实现 models 与 `map_state`**

`map_state(state, finished)`：`Live && finished → Seeding`；`Live → Downloading`；`Paused → Paused`；`Initializing → Initializing`；其余 → `Error`。**签名**：`pub(crate) fn map_state(state: TorrentStatsState, finished: bool) -> BTState`。

- [ ] **Step 4: 让测试通过并生成绑定**

Run:
```bash
cargo test -p anixbt-ffi maps_finished_live_to_seeding
cargo build --release --manifest-path core/Cargo.toml -p anixbt-ffi
cargo run --release --manifest-path core/Cargo.toml -p uniffi-bindgen -- generate \
  --library core/target/release/libanixbt.dylib --language swift --out-dir build/generated
```
Expected: 测试通过；`build/generated/` 出现 `anixbt.swift`、`anixbtFFI.h`、`anixbtFFI.modulemap`。

- [ ] **Step 5: 提交**

```bash
git add -A && git commit -m "feat: expose librqbit session over uniffi"
```

---

### Task 3: 双架构 XCFramework 与 Package.swift

**Files:**
- Create: `scripts/build-xcframework.sh`
- Create: `Package.swift`
- Create: `Sources/AniXBT/AniXBT.swift`（`public import` 说明 + 包装，生成文件放入同目录）
- Create: `Tests/AniXBTKitTests/SessionLifecycleTests.swift`
- Create: `Artifacts/AnixBTFFI.xcframework/`（脚本产物，提交）

**Interfaces:**
- Consumes: Task 2 的 UniFFI 接口
- Produces:
  - SPM product `AniXBT`（library），platform `.macOS(.v12)`
  - Swift `BTSession(config:)` 可用，`snapshot()` 返回 `[]`

- [ ] **Step 1: 写失败的 Swift 生命周期测试**

```swift
import XCTest
@testable import AniXBT

final class SessionLifecycleTests: XCTestCase {
    func testStartsAndShutsDown() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("anixbt-\(UUID().uuidString)", isDirectory: true)
        let config = BTConfig(
            downloadDirectory: root.appendingPathComponent("dl").path,
            stateDirectory: root.appendingPathComponent("state").path,
            downloadLimitBps: nil, uploadLimitBps: nil, listenPort: nil,
            enableDht: false, enableLsd: false
        )
        let session = try await BTSession(config: config)
        let snaps = try await session.snapshot()
        XCTAssertEqual(snaps.count, 0)
        await session.shutdown()
    }
}
```

- [ ] **Step 2: 运行测试确认失败**

Run: `swift test --package-path /Users/jimhuang/Dev/AniXBTKit --filter SessionLifecycleTests`
Expected: 失败（无 `Package.swift`）。

- [ ] **Step 3: 实现构建脚本**

`scripts/build-xcframework.sh` 步骤：
1. `rustup target add x86_64-apple-darwin`（已装则跳过）。
2. `MACOSX_DEPLOYMENT_TARGET=12.0 cargo build --release --locked --target aarch64-apple-darwin -p anixbt-ffi`，x86_64 同理。
3. `lipo -create` 两个 `libanixbt.a` → `build/libanixbt.a`。
4. 用 `aarch64` 的 `libanixbt.dylib` 跑 `uniffi-bindgen generate --language swift --out-dir build/generated`。
5. 组织 `build/headers/`：复制 `anixbtFFI.h`，把 `anixbtFFI.modulemap` 改名为 `module.modulemap`。
6. `xcodebuild -create-xcframework -library build/libanixbt.a -headers build/headers -output Artifacts/AnixBTFFI.xcframework`（已存在先删除）。
7. 复制 `build/generated/anixbt.swift` → `Sources/AniXBT/anixbt.swift`。
8. 对生成 Swift 做并发修补：把 `fileprivate let uniffiContinuationHandleMap` 与 `private var initializationResult` 前加 `nonisolated(unsafe)`。

脚本必须可重复执行；失败退出码非 0。

- [ ] **Step 4: 写 Package.swift**

```swift
// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AniXBTKit",
    platforms: [.macOS(.v12)],
    products: [.library(name: "AniXBT", targets: ["AniXBT"])],
    targets: [
        .binaryTarget(name: "AnixBTFFI", path: "Artifacts/AnixBTFFI.xcframework"),
        .target(
            name: "AniXBT",
            dependencies: ["AnixBTFFI"],
            linkerSettings: [
                .linkedLibrary("resolv"),
                .linkedFramework("Security"),
                .linkedFramework("SystemConfiguration"),
                .linkedFramework("CoreFoundation"),
            ]
        ),
        .testTarget(name: "AniXBTKitTests", dependencies: ["AniXBT"]),
    ]
)
```

- [ ] **Step 5: 生成产物并让测试通过**

Run:
```bash
bash scripts/build-xcframework.sh
swift test --package-path /Users/jimhuang/Dev/AniXBTKit --filter SessionLifecycleTests
```
Expected: XCFramework 同时含 `macos-arm64` 与 `macos-x86_64`（`lipo -info` 检查）；测试 PASS。若链接报缺符号，按报错在 `linkerSettings` 增补系统库。

- [ ] **Step 6: 提交（含 XCFramework）**

```bash
git add -A && git commit -m "build: ship universal anixbt xcframework via spm"
```

---

### Task 4: add / snapshot / 文件选择

**Files:**
- Create: `Tests/Fixtures/make_fixture.py`
- Create: `Tests/Fixtures/hello.torrent`（生成后提交）
- Modify: `core/crates/anixbt-ffi/src/ffi.rs`
- Test: `Tests/AniXBTKitTests/AddTorrentTests.swift`

**Interfaces:**
- Consumes: Task 3 的 `BTSession`
- Produces: `add`、`snapshot`、`setOnlyFiles` 的完整行为：
  - `snapshot().files` 顺序与 torrent 内文件顺序一致
  - `set_only_files(hash, [1])` 后仅索引 1 的 `included == true`

- [ ] **Step 1: 生成两文件测试种子**

`make_fixture.py` 用最小 bencode 生成：`name = "hello"`，`piece length = 16384`，`pieces = sha1(b"hello" + b"world!")`，`files = [{length:5, path:["a.txt"]}, {length:6, path:["b.txt"]}]`。运行它生成 `Tests/Fixtures/hello.torrent`。

- [ ] **Step 2: 写失败测试**

```swift
func testAddSnapshotAndSelectFiles() async throws {
    let session = try await makeSession()
    let torrent = try XCTUnwrap(Bundle.module.url(forResource: "hello", withExtension: "torrent"))
    let handle = try await session.add(.torrentFile(torrent), to: nil)
    XCTAssertEqual(handle.hash.count, 40)

    let snap = try XCTUnwrap(try await session.snapshot().first { $0.hash == handle.hash })
    XCTAssertEqual(snap.totalBytes, 11)
    XCTAssertEqual(snap.files.map(\.index), [0, 1])
    XCTAssertTrue(snap.files.allSatisfy(\.included))

    try await session.setOnlyFiles(hash: handle.hash, indices: [1])
    let after = try XCTUnwrap(try await session.snapshot().first { $0.hash == handle.hash })
    XCTAssertEqual(after.files.map(\.included), [false, true])
    await session.shutdown()
}
```

（测试 target 需把 `Tests/Fixtures` 作为 resources；在 `Package.swift` 的 testTarget 加 `resources: [.copy("Fixtures")]`。）

- [ ] **Step 3: 运行确认失败**

Run: `swift test --package-path /Users/jimhuang/Dev/AniXBTKit --filter AddTorrentTests`
Expected: FAIL（`add`/`setOnlyFiles` 未实现或返回空）。

- [ ] **Step 4: 实现 add / snapshot / setOnlyFiles**

Rust 侧：
- source 映射：`Magnet(s) → AddTorrent::from_url(s)`；`TorrentUrl(s) → from_url`；`TorrentFile(path) → from_local_filename`；`Bytes(b) → from_torrent_bytes(b, None)`（名字以 9.1.0 为准）。
- `AddTorrentOptions { output_folder, overwrite: true, only_files: None, ..Default::default() }`。
- 返回 `BTHandle`：`hash = hex(info_hash)` 小写；`name`；`already_managed`（`AddTorrentResponse::AlreadyManaged` 为 true）。
- `snapshot` 遍历 `session.with_torrents`：用 `stats()` 取 `state/file_progress/progress_bytes/uploaded_bytes/total_bytes/finished/error`；`live` 里取下载/上传速度与 ETA（字段以 docs.rs 为准）；`files` 用 `with_metadata` 的 file 列表 + `only_files()` 计算 `included`。
- 输出目录不可写：`add` 前用 `std::fs::create_dir_all` + 写探针文件，失败返回 `BTError::Io`。
- `set_only_files`：`HashSet<usize>` 传给 `session.update_only_files`；空集合直接返回 `BTError::InvalidSource("至少选择一个文件")`。

- [ ] **Step 5: 让测试通过**

Run: `swift test --package-path /Users/jimhuang/Dev/AniXBTKit --filter AddTorrentTests`
Expected: PASS（快照包含 11 字节、两个文件、选择后 included 翻转）。

- [ ] **Step 6: 提交**

```bash
git add -A && git commit -m "feat: add torrents, snapshot progress and file selection"
```

---

### Task 5: 控制、限速、持久化与错误

**Files:**
- Modify: `core/crates/anixbt-ffi/src/ffi.rs`
- Test: `Tests/AniXBTKitTests/ControlTests.swift`

**Interfaces:**
- Consumes: Task 4 的 `add` / `snapshot`
- Produces:
  - `pause` 后 `snapshot.state == .paused`；`resume` 后不为 `.paused`
  - `remove(deleteFiles: true)` 后 `snapshot` 不再包含该 hash
  - 同状态目录重建 session 后能再次看到该 hash
  - `updateLimits` 不中断任务；`0`/`nil` 视为不限速

- [ ] **Step 1: 写失败测试**

覆盖：
1. `pause` → `state == .paused`；`resume` → `state != .paused`。
2. `updateLimits(downloadBps: 131_072, uploadBps: 0)` 不抛错，随后 `snapshot` 仍能返回。
3. `updateLimits(downloadBps: -1)` 抛 `BTError`（Swift 侧用 Int 接收，负数校验后报错）。
4. `remove(deleteFiles: true)` 后 hash 消失。
5. 关闭 session，用同一 `stateDirectory` 新建，`snapshot` 含该 hash；且 `state != .error`。
6. 非法 source：`add(.magnet("not a magnet"), to: nil)` 抛错。
7. 状态目录损坏：写入非法 JSON 到 `state/*.json` 后仍能启动（不崩溃）。

- [ ] **Step 2: 运行确认失败**

Run: `swift test --package-path /Users/jimhuang/Dev/AniXBTKit --filter ControlTests`
Expected: FAIL。

- [ ] **Step 3: 实现控制与限速**

- `pause/resume`：`session.get(TorrentIdOrHash::Hash(id20))` → `session.pause(&handle)` / `unpause(&handle)`；找不到 → `BTError::NotFound`。
- `remove`：`session.delete(TorrentIdOrHash, delete_files)`。
- `update_limits`：`let dl = download_bps.and_then(NonZeroU32::new)`（0 → None）；`session.ratelimits.set_download_bps(dl)`；上传同理；负数在 FFI 用 `Option<i64>` 接收后校验，避免 `u32` 回绕。
- 数值校验：负值 → `BTError::InvalidSource("限速不能为负")`。

- [ ] **Step 4: 让测试通过**

Run: `swift test --package-path /Users/jimhuang/Dev/AniXBTKit --filter ControlTests`
Expected: 全部 PASS。

- [ ] **Step 5: 提交**

```bash
git add -A && git commit -m "feat: pause resume remove limits and persistence"
```

---

### Task 6: 文档、许可与发布流程

**Files:**
- Modify: `README.md`
- Create: `.github/workflows/release.yml`
- Create: `CHANGELOG.md`

**Interfaces:**
- Consumes: 全部
- Produces: 可被主工程以 `.package(path:)` 依赖的稳定包；tag 构建流程

- [ ] **Step 1: 写 README**

必须包含：安装方式（`.package(path:)`）、API 示例（初始化、add、snapshot、pause、shutdown）、构建 XCFramework 的命令、升级 librqbit 的步骤、许可说明、macOS 12+ / 双架构说明。

- [ ] **Step 2: 写 GitHub Actions**

`macos-14` runner：checkout → `rustup target add x86_64-apple-darwin` → `bash scripts/build-xcframework.sh` → `swift test` → 仅在 `v*` tag 时把 `Artifacts/AnixBTFFI.xcframework` 打包上传到 Release，并附 SHA256。

- [ ] **Step 3: 验证整包**

Run:
```bash
swift test --package-path /Users/jimhuang/Dev/AniXBTKit
bash scripts/build-xcframework.sh && git status --short
```
Expected: 测试全绿；脚本重复执行后 `git status` 只显示预期产物（无额外脏文件）。

- [ ] **Step 4: 提交并打 tag**

```bash
git add -A && git commit -m "docs: usage, licensing and release workflow"
git tag v0.1.0
```

---

## 自查记录（Self-Review）

- 规格覆盖：独立包（任务 1–3）、UniFFI API（2）、双架构 XCFramework（3）、add/snapshot/文件选择（4）、控制/限速/持久化/错误（5）、许可与发布（6）、进程内无子进程（全局约束）。
- 类型一致性：`BTConfig`、`BTSnapshot`、`BTFile`、`BTHandle`、`BTState`、`BTSource`、`BTError` 在任务 2 定义，任务 3–5 直接使用。
- Review Focus 的五条均有测试归属：目录不可写（任务 4）、状态 JSON 损坏（5）、删除边界（5）、重启恢复（5）、限速边界（5）。
- 未覆盖：真机公网磁力冒烟属于主工程集成阶段（另一份计划），不在本包计划内。
