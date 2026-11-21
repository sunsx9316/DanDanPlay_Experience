//
//  TransmissionSetupTests.swift
//  AniXPlayerTests
//

import XCTest

final class TransmissionSetupTests: XCTestCase {
    func testManualCommandEnablesRPCOnPort9091() {
        let command = TransmissionSetup.manualCommand
        XCTAssertTrue(command.contains("org.m0k.transmission RPC -bool true"))
        XCTAssertTrue(command.contains("RPCPort -int 9091"))
    }

    func testManualStepsMentionRemotePreferences() {
        let steps = TransmissionSetup.manualSteps
        XCTAssertTrue(steps.contains("远程"))
        XCTAssertTrue(steps.contains("9091"))
    }
}
