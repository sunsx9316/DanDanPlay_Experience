//
//  BTEngineRouter.swift
//  AniXPlayer
//
//  macOS：按设置在内置 librqbit 与外部 Transmission 之间切换。
//

import Foundation

final class BTEngineRouter: BTEngine, DownloadEngine {

    private let preferences: DownloadPreferences
    private let rqbit: RqbitDownloadEngine
    private let transmission: TransmissionRPCEngine

    init(preferences: DownloadPreferences = .shared) {
        self.preferences = preferences
        self.rqbit = RqbitDownloadEngine(preferences: preferences)
        self.transmission = TransmissionRPCEngine(configuration: preferences.rpcConfiguration)
    }

    var isUsingBuiltin: Bool {
        preferences.btEngineMode == .builtin
    }

    private var active: BTEngine {
        isUsingBuiltin ? rqbit : transmission
    }

    func availableVersion() async throws -> String {
        try await active.availableVersion()
    }

    func add(task: DownloadTask) async throws -> String? {
        try await active.add(task: task)
    }

    func start(task: DownloadTask) async throws {
        try await active.start(task: task)
    }

    func pause(task: DownloadTask) async throws {
        try await active.pause(task: task)
    }

    func stop(task: DownloadTask) async throws {
        try await active.stop(task: task)
    }

    func remove(task: DownloadTask, deleteFiles: Bool) async throws {
        try await active.remove(task: task, deleteFiles: deleteFiles)
    }

    func refresh(tasks: [DownloadTask]) async throws -> [DownloadTaskUpdate] {
        try await active.refresh(tasks: tasks)
    }

    func setFilesWanted(task: DownloadTask, indices: [Int], wanted: Bool) async throws {
        try await active.setFilesWanted(task: task, indices: indices, wanted: wanted)
    }

    func setFilePriority(
        task: DownloadTask,
        indices: [Int],
        priority: TransmissionFilePriority
    ) async throws {
        try await active.setFilePriority(task: task, indices: indices, priority: priority)
    }

    func applyLimits(downloadKBps: Int, uploadKBps: Int, seedRatio: Double) async throws {
        try await active.applyLimits(
            downloadKBps: downloadKBps,
            uploadKBps: uploadKBps,
            seedRatio: seedRatio
        )
    }

    func updateConfiguration() async {
        transmission.update(configuration: preferences.rpcConfiguration)
        await rqbit.updateConfiguration()
    }

    func shutdown() async {
        await rqbit.shutdown()
        await transmission.shutdown()
    }
}
