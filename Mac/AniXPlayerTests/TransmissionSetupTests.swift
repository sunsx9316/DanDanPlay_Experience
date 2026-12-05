//
//  TransmissionSetupTests.swift
//  AniXPlayerTests
//

import XCTest

final class TransmissionSetupTests: XCTestCase {
    func testManualStepsMentionRemotePreferences() {
        let steps = TransmissionSetup.manualSteps
        XCTAssertTrue(steps.contains("远程"))
        XCTAssertTrue(steps.contains("9091"))
        XCTAssertFalse(steps.contains("defaults write"))
    }
}
