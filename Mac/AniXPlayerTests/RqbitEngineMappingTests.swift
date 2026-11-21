//
//  RqbitEngineMappingTests.swift
//  AniXPlayerTests
//
//  macOS：AniXBT 快照到下载任务的映射。
//

import XCTest
import AniXBT

final class RqbitEngineMappingTests: XCTestCase {

    private func makeSnapshot(
        state: BTState = .downloading,
        finished: Bool = false
    ) -> BTSnapshot {
        BTSnapshot(
            hash: "0123456789abcdef0123456789abcdef01234567",
            name: "示例",
            state: state,
            progress: 0.5,
            downloadedBytes: 512,
            uploadedBytes: 64,
            totalBytes: 1024,
            downloadBps: 2048,
            uploadBps: 128,
            etaSeconds: 12,
            peersLive: 3,
            peersSeen: 10,
            peersConnecting: 1,
            error: nil,
            files: [
                BTFile(index: 0, path: "a.mkv", length: 1024, downloaded: 512, included: true)
            ]
        )
    }

    private func makeTask() -> DownloadTask {
        DownloadTask(
            kind: .magnet,
            source: "magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567",
            title: "示例",
            savePath: "/tmp/anixbt-mapping",
            engineTaskID: "0123456789abcdef0123456789abcdef01234567"
        )
    }

    func testStateMapping() {
        XCTAssertEqual(RqbitSnapshotMapper.mapState(makeSnapshot(state: .initializing)), .downloading)
        XCTAssertEqual(RqbitSnapshotMapper.mapState(makeSnapshot(state: .downloading)), .downloading)
        XCTAssertEqual(RqbitSnapshotMapper.mapState(makeSnapshot(state: .seeding)), .seeding)
        XCTAssertEqual(RqbitSnapshotMapper.mapState(makeSnapshot(state: .paused)), .paused)
        XCTAssertEqual(RqbitSnapshotMapper.mapState(makeSnapshot(state: .error)), .failed)
    }

    func testUpdateFieldsAndFilePaths() {
        let task = makeTask()
        let update = RqbitSnapshotMapper.makeUpdate(
            task: task,
            snapshot: makeSnapshot(),
            status: .downloading
        )
        XCTAssertEqual(update.taskID, task.id)
        XCTAssertEqual(update.title, "示例")
        XCTAssertEqual(update.progress, 0.5)
        XCTAssertEqual(update.downloadedBytes, 512)
        XCTAssertEqual(update.totalBytes, 1024)
        XCTAssertEqual(update.downloadSpeed, 2048)
        XCTAssertEqual(update.uploadSpeed, 128)
        XCTAssertEqual(update.etaSeconds, 12)
        XCTAssertEqual(update.engineTaskID, "0123456789abcdef0123456789abcdef01234567")
        XCTAssertEqual(update.filePaths, ["/tmp/anixbt-mapping/a.mkv"])
        XCTAssertEqual(update.files.first?.isWanted, true)
        XCTAssertFalse(update.isStreaming)
    }

    func testSeedingKeepsUploadSpeed() {
        let update = RqbitSnapshotMapper.makeUpdate(
            task: makeTask(),
            snapshot: makeSnapshot(state: .seeding),
            status: .seeding
        )
        XCTAssertEqual(update.status, .seeding)
        XCTAssertEqual(update.uploadSpeed, 128)
    }
}
