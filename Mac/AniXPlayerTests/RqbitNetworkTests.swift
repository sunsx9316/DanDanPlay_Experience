//
//  RqbitNetworkTests.swift
//  AniXPlayerTests
//
//  macOS：内置内核真实网络冒烟。设置 ANIX_BT_NETWORK_TEST=1 运行。
//

import XCTest

final class RqbitNetworkTests: XCTestCase {

    private final class MemoryCredentialStore: TransmissionCredentialStore {
        func readPassword() throws -> String? { nil }
        func savePassword(_ password: String?) throws {}
    }

    func testEngineMovesFromQueuedToDownloading() async throws {
        // xcodebuild 的测试进程不继承 shell 环境变量，用标记文件开启。
        guard FileManager.default.fileExists(atPath: "/tmp/anix-bt-network-test") else {
            throw XCTSkip("create /tmp/anix-bt-network-test to run")
        }
        let suite = "RqbitNetworkTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("RqbitNetworkTests-\(UUID().uuidString)", isDirectory: true)
        let preferences = DownloadPreferences(
            defaults: defaults,
            credentialStore: MemoryCredentialStore()
        )
        preferences.setDefaultSaveDirectory(
            root.appendingPathComponent("dl", isDirectory: true),
            bookmark: nil
        )
        let engine = RqbitDownloadEngine(
            preferences: preferences,
            stateDirectory: root.appendingPathComponent("state", isDirectory: true)
        )
        defer { Task { await engine.shutdown() } }

        let magnet = "magnet:?xt=urn:btih:08ada5a7a6183aae1e09d831df6748d566095a10&dn=Sintel"
        let task = DownloadTask(
            kind: .magnet,
            source: magnet,
            title: "Sintel",
            savePath: root.appendingPathComponent("out", isDirectory: true).path,
            engineTaskID: "08ada5a7a6183aae1e09d831df6748d566095a10"
        )

        try await engine.start(task: task)
        var sawDownloading = false
        var downloaded: Int64 = 0
        let started = Date()
        let deadline = started.addingTimeInterval(20)
        while Date() < deadline {
            if let update = try await engine.refresh(tasks: [task]).first {
                downloaded = max(downloaded, update.downloadedBytes)
                print("NET status=\(update.status.rawValue) downloaded=\(update.downloadedBytes) total=\(update.totalBytes) elapsed=\(Date().timeIntervalSince(started))")
                if update.status == .downloading && update.downloadedBytes > 0 {
                    sawDownloading = true
                }
            } else {
                print("NET no update elapsed=\(Date().timeIntervalSince(started))")
            }
            if downloaded >= 2 * 1024 * 1024 && sawDownloading { break }
            try await Task.sleep(nanoseconds: 1_000_000_000)
        }
        XCTAssertTrue(sawDownloading, "任务应进入下载中")
        XCTAssertGreaterThanOrEqual(downloaded, 2 * 1024 * 1024, "20 秒内应至少下载 2 MB")
    }
}
