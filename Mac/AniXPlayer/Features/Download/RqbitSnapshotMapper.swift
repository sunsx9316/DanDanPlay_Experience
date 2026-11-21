//
//  RqbitSnapshotMapper.swift
//  AniXPlayer
//
//  macOS：把 AniXBT 快照映射成下载中心的任务更新（纯逻辑，便于单测）。
//

import Foundation
import AniXBT

enum RqbitSnapshotMapper {

    static func mapState(_ snapshot: BTSnapshot) -> DownloadTaskStatus {
        switch snapshot.state {
        case .initializing:
            // 元数据解析/校验也是“正在下载”的组成部分；避免在下载中与等待中之间闪烁。
            return .downloading
        case .downloading:
            return .downloading
        case .seeding:
            return .seeding
        case .paused:
            return .paused
        case .error:
            return .failed
        }
    }

    static func makeUpdate(
        task: DownloadTask,
        snapshot: BTSnapshot,
        status: DownloadTaskStatus
    ) -> DownloadTaskUpdate {
        let files = snapshot.files.map { file in
            DownloadFileProgress(
                index: Int(file.index),
                path: file.path,
                length: Int64(file.length),
                completedBytes: Int64(file.downloaded),
                isWanted: file.included
            )
        }
        let paths = snapshot.files.map {
            URL(fileURLWithPath: task.savePath, isDirectory: true)
                .appendingPathComponent($0.path)
                .path
        }
        return DownloadTaskUpdate(
            taskID: task.id,
            kind: task.kind,
            title: snapshot.name,
            status: status,
            progress: snapshot.progress,
            downloadedBytes: Int64(snapshot.downloadedBytes),
            totalBytes: Int64(snapshot.totalBytes),
            downloadSpeed: Int64(snapshot.downloadBps),
            uploadSpeed: Int64(snapshot.uploadBps),
            etaSeconds: snapshot.etaSeconds.map(Int.init),
            errorMessage: snapshot.error,
            engineTaskID: snapshot.hash,
            filePaths: paths,
            files: files,
            isStreaming: false,
            streamPath: nil
        )
    }
}
