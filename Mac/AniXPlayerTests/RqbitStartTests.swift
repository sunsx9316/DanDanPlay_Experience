//
//  RqbitStartTests.swift
//  AniXPlayerTests
//
//  macOS：磁力/种子任务只带 info hash 时，start 必须先添加再继续。
//

import XCTest

final class RqbitStartTests: XCTestCase {

    private final class MemoryCredentialStore: TransmissionCredentialStore {
        func readPassword() throws -> String? { nil }
        func savePassword(_ password: String?) throws {}
    }

    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "RqbitStartTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testStartAddsTorrentWhenOnlyHashIsKnown() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("RqbitStartTests-\(UUID().uuidString)", isDirectory: true)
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
        let fixture = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/hello.torrent")
        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.path))
        let bogusHash = String(repeating: "f", count: 40)
        let task = DownloadTask(
            kind: .torrent,
            source: fixture.path,
            title: "hello",
            savePath: root.appendingPathComponent("out", isDirectory: true).path,
            engineTaskID: bogusHash
        )
        defer { Task { await engine.shutdown() } }

        try await engine.start(task: task)

        let updates = try await engine.refresh(tasks: [task])
        let update = try XCTUnwrap(updates.first)
        XCTAssertEqual(update.engineTaskID?.count, 40)
        XCTAssertNotEqual(update.engineTaskID, bogusHash)
    }
}
