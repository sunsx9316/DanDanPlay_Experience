//
//  BTEngine.swift
//  AniXPlayer
//
//  macOS：BT 引擎统一接口。内置 librqbit 与外部 Transmission 都实现它。
//

import Foundation

protocol BTEngine: AnyObject {
    /// 返回内核版本，用于“已连接”提示。
    func availableVersion() async throws -> String

    func add(task: DownloadTask) async throws -> String?
    func start(task: DownloadTask) async throws
    func pause(task: DownloadTask) async throws
    func stop(task: DownloadTask) async throws
    func remove(task: DownloadTask, deleteFiles: Bool) async throws
    func refresh(tasks: [DownloadTask]) async throws -> [DownloadTaskUpdate]

    func setFilesWanted(task: DownloadTask, indices: [Int], wanted: Bool) async throws
    func setFilePriority(task: DownloadTask, indices: [Int], priority: TransmissionFilePriority) async throws

    /// 0 表示不限速；单位 KB/s。seedRatio 只对外部 Transmission 生效。
    func applyLimits(downloadKBps: Int, uploadKBps: Int, seedRatio: Double) async throws

    func updateConfiguration() async
    func shutdown() async
}
