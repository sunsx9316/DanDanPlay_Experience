//
//  TransmissionAutoSetupTests.swift
//  AniXPlayerTests
//
//  真实启动 Transmission 的测试；创建 /tmp/anix-transmission-setup-test 才运行。
//

import XCTest

final class TransmissionAutoSetupTests: XCTestCase {
    func testAutoConfigureEnablesRPC() async throws {
        guard FileManager.default.fileExists(atPath: "/tmp/anix-transmission-setup-test") else {
            throw XCTSkip("create /tmp/anix-transmission-setup-test to run")
        }
        guard TransmissionSetup.isInstalled else {
            throw XCTSkip("Transmission not installed")
        }
        if TransmissionSetup.isRunning {
            // 测试机上正在运行会影响验证；跳过而不是替用户重启。
            throw XCTSkip("quit Transmission before running")
        }

        let result = TransmissionSetup.attemptAutoConfigure()
        XCTAssertTrue(result.success, "自动配置应写入偏好并启动 App")

        let deadline = Date().addingTimeInterval(15)
        var listening = false
        while Date() < deadline {
            listening = await Self.rpcIsListening()
            if listening { break }
            try await Task.sleep(nanoseconds: 500_000_000)
        }
        XCTAssertTrue(listening, "9091 应在启动后开始监听")
    }

    private static func rpcIsListening() async -> Bool {
        let configuration = TransmissionRPCConfiguration(host: "127.0.0.1", port: 9091)
        let client = TransmissionRPCClient(configuration: configuration)
        return (try? await client.sessionGet()) != nil
    }
}
