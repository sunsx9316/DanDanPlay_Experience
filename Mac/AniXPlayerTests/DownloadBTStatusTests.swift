//
//  DownloadBTStatusTests.swift
//  AniXPlayerTests
//
//  macOS：内置 BT 内核引入后的状态机与偏好默认值。
//

import XCTest

final class DownloadBTStatusTests: XCTestCase {

    private final class MemoryCredentialStore: TransmissionCredentialStore {
        var value: String?
        func readPassword() throws -> String? { value }
        func savePassword(_ password: String?) throws { value = password }
    }

    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "DownloadBTStatusTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testSeedingCapabilities() {
        XCTAssertTrue(DownloadTaskStatus.seeding.canPause)
        XCTAssertTrue(DownloadTaskStatus.seeding.canStop)
        XCTAssertFalse(DownloadTaskStatus.seeding.canStart)
        XCTAssertFalse(DownloadTaskStatus.seeding.isActive)
        XCTAssertEqual(DownloadTaskStatus.seeding.displayName, "做种中")
    }

    func testSeedingTransitions() {
        XCTAssertTrue(DownloadTaskStatus.downloading.canTransition(to: .seeding))
        XCTAssertTrue(DownloadTaskStatus.paused.canTransition(to: .seeding))
        XCTAssertTrue(DownloadTaskStatus.stopped.canTransition(to: .seeding))
        XCTAssertTrue(DownloadTaskStatus.seeding.canTransition(to: .paused))
        XCTAssertTrue(DownloadTaskStatus.seeding.canTransition(to: .stopped))
        XCTAssertTrue(DownloadTaskStatus.seeding.canTransition(to: .completed))
        XCTAssertTrue(DownloadTaskStatus.seeding.canTransition(to: .failed))
        XCTAssertFalse(DownloadTaskStatus.completed.canTransition(to: .seeding))
    }

    func testFreshInstallDefaultsToExternal() {
        let prefs = DownloadPreferences(defaults: defaults, credentialStore: MemoryCredentialStore())
        XCTAssertEqual(prefs.btEngineMode, .external)
        XCTAssertTrue(prefs.pauseAfterCompletion)
    }

    func testLegacyRPCPrefersExternal() {
        defaults.set("192.168.1.10", forKey: "download.rpcHost")
        defaults.set(9091, forKey: "download.rpcPort")
        let prefs = DownloadPreferences(defaults: defaults, credentialStore: MemoryCredentialStore())
        XCTAssertEqual(prefs.btEngineMode, .external)
    }

    func testExplicitModeAndAutoPauseOverride() {
        let prefs = DownloadPreferences(defaults: defaults, credentialStore: MemoryCredentialStore())
        prefs.setBTEngineMode(.builtin)
        prefs.setPauseAfterCompletion(false)
        XCTAssertEqual(prefs.btEngineMode, .builtin)
        XCTAssertFalse(prefs.pauseAfterCompletion)
        // 旧版本留下的 builtin（非显式选择）应回到 external。
        defaults.set("builtin", forKey: "download.btEngineMode")
        defaults.set(false, forKey: "download.btEngineMode.explicitBuiltin")
        XCTAssertEqual(prefs.btEngineMode, .external)
    }
}
