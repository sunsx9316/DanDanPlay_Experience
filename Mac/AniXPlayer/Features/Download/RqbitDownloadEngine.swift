//
//  RqbitDownloadEngine.swift
//  AniXPlayer
//
//  macOS：进程内 librqbit（AniXBT SPM 包）。无子进程、无 RPC。
//

import Foundation
import AniXBT

final class RqbitDownloadEngine: BTEngine {

    private let preferences: DownloadPreferences
    private let stateDirectoryOverride: URL?
    private let lock = NSLock()
    private var cachedSession: BTSession?
    private var startingSession: Task<BTSession, Error>?
    private var scopedURLs: [String: URL] = [:]
    /// 有些任务创建时只带磁力 info hash；添加后记住内核返回的真实 hash。
    private var resolvedHashes: [UUID: String] = [:]
    private let logQueue = DispatchQueue(label: "com.anixplayer.bt.log")
    private var lastLogSignature: [UUID: (Date, String)] = [:]

    init(preferences: DownloadPreferences, stateDirectory: URL? = nil) {
        self.preferences = preferences
        self.stateDirectoryOverride = stateDirectory
    }

    // MARK: Session

    static var logDirectoryURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base
            .appendingPathComponent("AniXPlayer", isDirectory: true)
            .appendingPathComponent("bt-state", isDirectory: true)
    }

    /// 供设置页“打开内核日志”使用。
    static var logFileURL: URL {
        logDirectoryURL.appendingPathComponent("bt.log")
    }

    private func log(_ message: String) {
        let formatter = ISO8601DateFormatter()
        let line = "[\(formatter.string(from: Date()))] \(message)\n"
        NSLog("AniXBT %@", message)
        let url = Self.logFileURL
        logQueue.async {
            try? FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
               let size = attributes[.size] as? Int,
               size > 2_000_000 {
                try? FileManager.default.removeItem(at: url)
            }
            if let handle = try? FileHandle(forWritingTo: url) {
                handle.seekToEndOfFile()
                handle.write(Data(line.utf8))
                try? handle.close()
            } else {
                try? Data(line.utf8).write(to: url)
            }
        }
    }

    private var stateDirectory: URL {
        if let stateDirectoryOverride {
            return stateDirectoryOverride
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base
            .appendingPathComponent("AniXPlayer", isDirectory: true)
            .appendingPathComponent("bt-state", isDirectory: true)
    }

    private func makeConfig() -> BTConfig {
        BTConfig.make(
            downloadDirectory: URL(fileURLWithPath: preferences.defaultSavePath, isDirectory: true),
            stateDirectory: stateDirectory,
            downloadLimitBps: preferences.downloadSpeedLimitKBps > 0
                ? preferences.downloadSpeedLimitKBps * 1024 : nil,
            uploadLimitBps: preferences.uploadSpeedLimitKBps > 0
                ? preferences.uploadSpeedLimitKBps * 1024 : nil,
            enableDht: true,
            enableLsd: true,
            restorePaused: true
        )
    }

    private func session() async throws -> BTSession {
        lock.lock()
        if let cachedSession {
            lock.unlock()
            return cachedSession
        }
        if let startingSession {
            lock.unlock()
            return try await startingSession.value
        }
        let config = makeConfig()
        log("创建内核会话 dl=\(config.downloadDirectory) state=\(config.stateDirectory) dht=\(config.enableDht)")
        let task = Task { try await BTSession(config: config) }
        startingSession = task
        lock.unlock()

        do {
            let session = try await task.value
            lock.lock()
            cachedSession = session
            startingSession = nil
            lock.unlock()
            log("内核就绪 listen=\(session.listenPort() ?? 0)")
            return session
        } catch {
            lock.lock()
            startingSession = nil
            lock.unlock()
            log("创建内核失败: \(error.localizedDescription)")
            throw error
        }
    }

    private func holdAccess(for task: DownloadTask) {
        lock.lock()
        defer { lock.unlock() }
        guard scopedURLs[task.savePath] == nil else { return }
        let access = DownloadFileAccess.resolveDirectory(
            path: task.savePath,
            bookmark: task.savePathBookmark
        )
        if let scoped = access.securityScopedURL {
            scopedURLs[task.savePath] = scoped
            log("持有目录授权 path=\(task.savePath)")
        } else {
            log("未取得目录授权 path=\(task.savePath)（沙箱下可能写盘失败）")
        }
    }

    private func releaseAccess(for task: DownloadTask) {
        lock.lock()
        let scoped = scopedURLs.removeValue(forKey: task.savePath)
        lock.unlock()
        scoped?.stopAccessingSecurityScopedResource()
    }

    // MARK: BTEngine

    func availableVersion() async throws -> String {
        let session = try await session()
        _ = session
        return "librqbit"
    }

    func add(task: DownloadTask) async throws -> String? {
        holdAccess(for: task)
        let session = try await session()
        let source: BTSource
        switch task.kind {
        case .magnet:
            source = .magnet(task.source)
        case .torrent:
            if task.source.hasPrefix("http://") || task.source.hasPrefix("https://") {
                source = .fromTorrentURL(URL(string: task.source)!)
            } else {
                source = .fromTorrentFile(URL(fileURLWithPath: task.source))
            }
        case .http:
            return nil
        }
        do {
            log("添加任务 kind=\(task.kind.rawValue) output=\(task.savePath) source=\(task.source.prefix(120))")
            let handle = try await session.add(
                source,
                to: URL(fileURLWithPath: task.savePath, isDirectory: true)
            )
            lock.lock()
            resolvedHashes[task.id] = handle.hash
            lock.unlock()
            log("任务已添加 hash=\(handle.hash) alreadyManaged=\(handle.alreadyManaged) name=\(handle.name ?? "-")")
            return handle.hash
        } catch {
            log("添加任务失败: \(error.localizedDescription)")
            releaseAccess(for: task)
            throw error
        }
    }

    func start(task: DownloadTask) async throws {
        holdAccess(for: task)
        let session = try await session()
        let snapshots = await session.snapshots()
        if let existing = task.engineTaskID?.lowercased(),
           snapshots.contains(where: { $0.hash.lowercased() == existing }) {
            try await session.resume(hash: existing)
            return
        }
        // 磁力任务在创建时就带上了 info hash，但内核里还没有这个任务。
        guard let hash = try await add(task: task) else {
            releaseAccess(for: task)
            throw DownloadEngineError.unsupportedSource(task.source)
        }
        do {
            log("继续任务 hash=\(hash)（已存在=\(snapshots.contains(where: { $0.hash.lowercased() == hash.lowercased() }))）")
            try await session.resume(hash: hash)
            lock.lock()
            resolvedHashes[task.id] = hash
            lock.unlock()
        } catch {
            log("继续任务失败 hash=\(hash): \(error.localizedDescription)")
            releaseAccess(for: task)
            throw error
        }
    }

    func pause(task: DownloadTask) async throws {
        let session = try await session()
        if let hash = task.engineTaskID, !hash.isEmpty {
            do {
                try await session.pause(hash: hash)
            } catch let error as BTError {
                if case .NotFound(_) = error {} else { throw error }
            }
        }
        lock.lock()
        resolvedHashes.removeValue(forKey: task.id)
        lock.unlock()
        releaseAccess(for: task)
    }

    func stop(task: DownloadTask) async throws {
        try await pause(task: task)
    }

    func remove(task: DownloadTask, deleteFiles: Bool) async throws {
        let session = try await session()
        if let hash = task.engineTaskID, !hash.isEmpty {
            do {
                try await session.remove(hash: hash, deleteFiles: deleteFiles)
            } catch let error as BTError {
                if case .NotFound(_) = error {} else { throw error }
            }
        }
        releaseAccess(for: task)
    }

    func refresh(tasks: [DownloadTask]) async throws -> [DownloadTaskUpdate] {
        let session = try await session()
        let snapshots = await session.snapshots()
        var byHash: [String: BTSnapshot] = [:]
        for snapshot in snapshots {
            byHash[snapshot.hash.lowercased()] = snapshot
        }

        let pauseAfterCompletion = preferences.pauseAfterCompletion
        var updates: [DownloadTaskUpdate] = []
        for task in tasks {
            lock.lock()
            let remembered = resolvedHashes[task.id]
            lock.unlock()
            guard let hash = (remembered ?? task.engineTaskID)?.lowercased(),
                  let snapshot = byHash[hash] else {
                let now = Date()
                if lastLogSignature[task.id]?.1 != "missing" || now.timeIntervalSince(lastLogSignature[task.id]?.0 ?? .distantPast) > 10 {
                    lastLogSignature[task.id] = (now, "missing")
                    log("内核中没有任务 task=\(task.id) hash=\(task.engineTaskID ?? "-")")
                }
                continue
            }
            var status = RqbitSnapshotMapper.mapState(snapshot)
            if status == .seeding, pauseAfterCompletion {
                try? await session.pause(hash: snapshot.hash)
                status = .completed
                releaseAccess(for: task)
            }
            let signature = "\(status.rawValue)|\(snapshot.downloadedBytes / 1_048_576)MB|\(snapshot.peersLive)|\(snapshot.peersSeen)|\(snapshot.error ?? "")"
            let now = Date()
            let previous = lastLogSignature[task.id]
            if previous?.1 != signature || now.timeIntervalSince(previous?.0 ?? .distantPast) > 10 {
                lastLogSignature[task.id] = (now, signature)
                log(
                    "状态 hash=\(snapshot.hash) state=\(status.rawValue) dl=\(snapshot.downloadedBytes)/\(snapshot.totalBytes) "
                    + "speed=\(snapshot.downloadBps)B/s peers(live/seen/connecting)=\(snapshot.peersLive)/\(snapshot.peersSeen)/\(snapshot.peersConnecting) "
                    + "error=\(snapshot.error ?? "-")"
                )
            }
            updates.append(
                RqbitSnapshotMapper.makeUpdate(task: task, snapshot: snapshot, status: status)
            )
        }
        return updates
    }

    func setFilesWanted(task: DownloadTask, indices: [Int], wanted: Bool) async throws {
        let session = try await session()
        guard let hash = task.engineTaskID, !hash.isEmpty else { return }
        let current = await session.snapshots().first { $0.hash.lowercased() == hash.lowercased() }
        guard current != nil else { return }
        let included: [UInt32] = current?.files.filter { $0.included }.map { $0.index } ?? []
        var selection = Set<UInt32>(included)
        let targets = Set(indices.map(UInt32.init))
        if wanted {
            selection.formUnion(targets)
        } else {
            selection.subtract(targets)
        }
        try await session.setOnlyFiles(hash: hash, indices: selection.sorted())
    }

    func setFilePriority(
        task: DownloadTask,
        indices: [Int],
        priority: TransmissionFilePriority
    ) async throws {
        // librqbit 只有 wanted/unwanted，没有优先级。
    }

    func applyLimits(downloadKBps: Int, uploadKBps: Int, seedRatio: Double) async throws {
        let session = try await session()
        try await session.setRateLimits(
            downloadBps: downloadKBps > 0 ? downloadKBps * 1024 : nil,
            uploadBps: uploadKBps > 0 ? uploadKBps * 1024 : nil
        )
    }

    func updateConfiguration() async {
        // 配置在会话创建时读取；限速通过 applyLimits 运行期更新。
    }

    func shutdown() async {
        lock.lock()
        let session = cachedSession
        cachedSession = nil
        let scoped = Array(scopedURLs.values)
        scopedURLs.removeAll()
        resolvedHashes.removeAll()
        lock.unlock()
        for url in scoped {
            url.stopAccessingSecurityScopedResource()
        }
        await session?.shutdown()
    }

    // MARK: Helpers

}
