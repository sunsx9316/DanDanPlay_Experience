> 历史计划（2026-11-21 已撤回内置内核，仅作记录）。

# macOS 内置 BT 内核接入 AniXPlayer Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 让 macOS 下载中心默认使用进程内 `AniXBT`（librqbit），外部 Transmission 降为高级选项；补齐做种状态、设置、迁移与启动对账。

**Architecture:** 新增 `BTEngine` 协议与 `BTEngineRouter`，在 `RqbitDownloadEngine`（进程内库）与现有 `TransmissionRPCEngine` 之间按偏好切换；`DownloadManager` 只依赖路由。`.seeding` 进入任务状态机；内置模式隐藏优先级/分享率/顺序下载，新增“完成后自动暂停”。

**Tech Stack:** Swift 5.9+/AppKit、`AniXBT`（本地 SPM 包）、XCTest（无宿主）、`xcodeproj` 脚本改工程。

**Spec:** `docs/superpowers/specs/2026-11-21-macos-builtin-bt-engine-design.md`

## Global Constraints

- 只改 macOS；iOS / tvOS 与 `Share/` 默认行为不变。
- 禁止手改 pbxproj；工程变更通过 `scripts/*.rb` 脚本完成。
- 内置模式不启动子进程、不配置 RPC；外部模式保持现状能力。
- 新安装默认内置；已有 BT 任务或已配置 RPC 的安装默认外部，切换需用户确认。
- 每个 BT 任务的 `savePath` 必须是独立目录（包契约）。
- 限速 `0`/nil 不限速，非零最小 16 KiB/s。
- 验证命令：`bash scripts/test-mac.sh`、`bash scripts/build-mac.sh Debug`、`bash scripts/build-all-platforms.sh`。

## Review Focus

- 切换到内置模式时，外部 daemon 仍在活动的重叠任务必须先暂停，避免两个客户端写同一批文件。
- 内置模式重启后，恢复的任务先暂停，只有 App 中状态为“下载中”的任务被重新启动。
- `.seeding` 任务可暂停/删除、显示上传速度、不被并发队列当成下载槽位。
- 内置模式的文件详情不显示优先级；点击不应调用不存在的接口。
- 外部模式回归：RPC、优先级、分享率、远程路径映射全部保持原行为。

---

### Task 1: 引入本地 SPM 包

**Files:**
- Create: `scripts/xcode_add_local_package.rb`
- Modify: `Mac/AniXPlayer.xcodeproj/project.pbxproj`（仅通过脚本）

**Interfaces:**
- Produces: `AniXPlayer` 与 `AniXPlayerTests` 两个 target 都能 `import AniXBT`。

- [ ] **Step 1: 写脚本**

脚本接收 `--path ../AniXBTKit --product AniXBT --targets AniXPlayer,AniXPlayerTests`；创建/复用 `XCLocalSwiftPackageReference`（relativePath 相对工程目录）；为每个 target 创建 `XCSwiftPackageProductDependency` 并加入 `package_product_dependencies` 与 `frameworks_build_phase`；幂等。

- [ ] **Step 2: 运行并验证**

```bash
ruby scripts/xcode_add_local_package.rb --path ../AniXBTKit --product AniXBT --targets AniXPlayer,AniXPlayerTests
bash scripts/build-mac.sh Debug
```

Expected: 解析本地包成功，编译通过。

- [ ] **Step 3: 提交**

```bash
git add scripts/xcode_add_local_package.rb Mac/AniXPlayer.xcodeproj/project.pbxproj
git commit -m "build(mac): link AniXBT local package"
```

---

### Task 2: 状态模型与偏好

**Files:**
- Modify: `Mac/AniXPlayer/Features/Download/DownloadModels.swift`
- Modify: `Mac/AniXPlayer/Features/Download/DownloadPreferences.swift`
- Test: `Mac/AniXPlayerTests/DownloadBTStatusTests.swift`

**Interfaces:**
- Produces:
  - `DownloadTaskStatus.seeding`（`displayName = "做种中"`，`canPause/canStop = true`，`canStart = false`，`isActive` 仍只含 queued/downloading）
  - 迁移：`downloading→seeding`、`seeding→paused/stopped/completed/failed`、`paused/stopped→seeding`
  - `DownloadPreferences.btEngineMode: BTEngineMode`（`builtin`/`external`）
  - `DownloadPreferences.pauseAfterCompletion: Bool`（默认 true）
  - `DownloadPreferences.hasExistingBTUsageOnDisk: Bool`（只读判断，供默认值）

- [ ] **Step 1: 写失败测试**

断言：`.seeding.canPause == true`、`.seeding.canStart == false`、`.downloading.canTransition(to: .seeding) == true`、`.seeding.canTransition(to: .paused) == true`；偏好默认：新 suite 无键 + 无 BT 任务 → `.builtin`；存在 `download.savePath` 或已配置 RPC → `.external`；`pauseAfterCompletion` 默认 true。

- [ ] **Step 2: 运行确认失败**

Run: `bash scripts/test-mac.sh Debug --only AniXPlayerTests/DownloadBTStatusTests`
Expected: 编译失败（无 `.seeding` / 新偏好）。

- [ ] **Step 3: 实现**

按 Interfaces 增加枚举、迁移和偏好键。默认模式判断放在 `DownloadPreferences`，用 `UserDefaults` 注入以便测试；不读取数据库。

- [ ] **Step 4: 通过测试并提交**

```bash
bash scripts/test-mac.sh Debug --only AniXPlayerTests/DownloadBTStatusTests
git add Mac/AniXPlayer/Features/Download/DownloadModels.swift Mac/AniXPlayer/Features/Download/DownloadPreferences.swift Mac/AniXPlayerTests/DownloadBTStatusTests.swift
git commit -m "feat(mac): seeding status and BT engine preference"
```

---

### Task 3: BTEngine 协议、路由与 Rqbit 引擎

**Files:**
- Create: `Mac/AniXPlayer/Features/Download/BTEngine.swift`
- Create: `Mac/AniXPlayer/Features/Download/BTEngineRouter.swift`
- Create: `Mac/AniXPlayer/Features/Download/RqbitDownloadEngine.swift`
- Modify: `Mac/AniXPlayer/Features/Download/DownloadEngines.swift`（Transmission 引擎声明遵循 `BTEngine`，`checkAvailability` 版本字符串适配）
- Test: `Mac/AniXPlayerTests/RqbitEngineMappingTests.swift`、`Mac/AniXPlayerTests/BTEngineRouterTests.swift`

**Interfaces:**
- `protocol BTEngine: AnyObject`：`checkAvailability() async throws -> String`、`add/start/pause/stop/remove/refresh`（同 `DownloadEngine`）、`setFilesWanted(task:indices:wanted:)`、`setFilePriority(task:indices:priority:)`、`applyLimits(downloadBps: Int?, uploadBps: Int?) async throws`、`shutdown() async`、`updateConfiguration()`。
- `RqbitDownloadEngine`：懒启动 `BTSession`；`engineTaskID = snapshot.hash`；`refresh` 把 `BTSnapshot` 映射为 `DownloadTaskUpdate`；`finished && pauseAfterCompletion` → 立即 `pause` 并返回 `.completed`；否则 `.seeding`；`setFilePriority` no-op。
- `BTEngineRouter`：按 `preferences.btEngineMode` 转发；`checkAvailability` 统一返回版本；`shutdown` 关闭两个后端。

- [ ] **Step 1: 写失败测试**

用构造的 `BTSnapshot` 断言映射：
`state .downloading/.paused/.completed`、进度与速度、`etaSeconds`、文件列表；`finished == true` + `pauseAfterCompletion == true` → `.completed`；false → `.seeding`；`setFilePriority` 不抛错。Router：`builtin` 走内置、`external` 走外部、切模式后调用对应 `shutdown`。

- [ ] **Step 2: 运行确认失败**

Run: `bash scripts/test-mac.sh Debug --only AniXPlayerTests/RqbitEngineMappingTests`
Expected: 编译失败。

- [ ] **Step 3: 实现并注册源文件**

新增文件后执行：
```bash
ruby scripts/xcode_project.rb mac add Mac/AniXPlayer/Features/Download/BTEngine.swift
ruby scripts/xcode_project.rb mac add Mac/AniXPlayer/Features/Download/BTEngineRouter.swift
ruby scripts/xcode_project.rb mac add Mac/AniXPlayer/Features/Download/RqbitDownloadEngine.swift
ruby scripts/xcode_test_source.rb Mac/AniXPlayerTests/RqbitEngineMappingTests.swift Mac/AniXPlayerTests/BTEngineRouterTests.swift
```

- [ ] **Step 4: 通过测试并提交**

```bash
bash scripts/test-mac.sh Debug --only AniXPlayerTests/RqbitEngineMappingTests
bash scripts/test-mac.sh Debug --only AniXPlayerTests/BTEngineRouterTests
git add -A Mac/AniXPlayer/Features/Download Mac/AniXPlayerTests
git commit -m "feat(mac): bt engine router and in-process rqbit engine"
```

---

### Task 4: DownloadManager 接线

**Files:**
- Modify: `Mac/AniXPlayer/Features/Download/DownloadManager.swift`
- Modify: `Mac/AppDelegate.swift`（或现有退出钩子，调用 `DownloadManager.shared.shutdown()`）
- Test: `Mac/AniXPlayerTests/DownloadBTReconcileTests.swift`（纯逻辑部分）

**Interfaces:**
- `btEngine` 改为 `BTEngineRouter`；`reloadSettings`/`checkBTAvailability` 走路由。
- `checkBTAvailability` 成功后：内置模式下对 App 中 `.downloading` 的 BT 任务调用 `start`，其余保持暂停。
- 轮询候选包含 `.seeding`（`pauseAfterCompletion == false` 时）。
- `apply()`：`.seeding` 不清零上传速度；`.completed` 保持原逻辑。
- `canChangeFilePriority`：内置模式返回 false。
- 限速：`applyLimits(downloadBps:uploadBps:)` 走路由；内置走 `BTSession.setRateLimits`。
- 退出：`shutdown()` 停止引擎。

- [ ] **Step 1: 写失败测试**（对账选择纯函数：输入任务状态 + 模式 → 需 resume 的 hash 集合）
- [ ] **Step 2: 实现并跑 `bash scripts/test-mac.sh`**
- [ ] **Step 3: 提交** `feat(mac): wire download manager to bt engine router`

---

### Task 5: 设置与 UI

**Files:**
- Modify: `Mac/AniXPlayer/Features/Download/DownloadSheets.swift`
- Modify: `Mac/AniXPlayer/Features/Download/DownloadLimitsSheet.swift`
- Modify: `Mac/AniXPlayer/Features/Download/DownloadViewController.swift`
- Modify: `Mac/AniXPlayer/Features/Download/DownloadModels.swift`（移动端不涉及）

**行为：**
- 设置新增“BT 内核：内置 / 外部 Transmission”分段控件；内置隐藏 RPC、分享率、远程路径、顺序下载；显示“完成后自动暂停”。
- 限速 sheet：内置模式只保留上传/下载限速与自动暂停；应用时调用 `manager.applyLimits`。
- 文件详情：内置隐藏优先级。
- 横幅：去掉安装引导；失败时提供“重试 / 切换外部内核”。
- 切换内置时若存在活动 BT 任务：确认后先在外部队列暂停这些任务再切换。

- [ ] **Step 1: 实现 UI 与切换确认**
- [ ] **Step 2: `bash scripts/build-mac.sh Debug` + 手工检查设置页**
- [ ] **Step 3: 提交** `feat(mac): builtin BT settings and UI`

---

### Task 6: 迁移提示与回归

**Files:**
- Modify: `Mac/AniXPlayer/Features/Download/DownloadViewController.swift`（一次性提示）
- Modify: `docs/superpowers/specs/2026-11-21-macos-builtin-bt-engine-design.md`（如实现有偏差）

- [ ] **Step 1: 外部模式下一次提示“内置内核可用，可切换”**
- [ ] **Step 2: 全量验证**

```bash
bash scripts/test-mac.sh
bash scripts/build-mac.sh Debug
bash scripts/build-all-platforms.sh
```

Expected: 测试全绿；三平台编译通过。

- [ ] **Step 3: 提交** `feat(mac): builtin BT migration notice and regressions`

## 自查记录

- 规格覆盖：SPM 引入（1）、状态/偏好（2）、路由与引擎（3）、管理器（4）、UI（5）、迁移与回归（6）。
- 类型一致：`BTEngineMode`/`.seeding` 在 2 定义，3–5 使用；`BTEngine` 在 3 定义，4–5 使用。
- Review Focus 五项分别落在任务 4（对账、并发/做种）、5（优先级隐藏、迁移暂停）、6（外部回归）。
