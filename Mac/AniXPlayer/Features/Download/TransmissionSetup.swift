//
//  TransmissionSetup.swift
//  AniXPlayer
//
//  macOS：尽力自动开启 Transmission RPC；失败时给出可执行的说明。
//

import AppKit
import CoreFoundation

enum TransmissionSetup {

    static let bundleIdentifier = "org.m0k.transmission"
    static let preferenceDomain = "org.m0k.transmission"
    static let rpcPort = 9091

    struct Result {
        var success: Bool
        /// nil 表示无需手动操作。
        var manualSteps: String?
        var didLaunchApp: Bool = false
    }

    static var isInstalled: Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) != nil
            || FileManager.default.fileExists(atPath: "/Applications/Transmission.app")
    }

    static var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).isEmpty
    }

    static var manualSteps: String {
        NSLocalizedString(
            """
            1. 打开 Transmission（可点下方“打开 Transmission”）
            2. 进入 设置/偏好设置 → 远程
            3. 勾选“允许远程访问”，端口保持 9091
            4. 如果同时勾选了“需要验证”，把用户名/密码填到下载设置的 RPC 栏
            5. 回到下载中心点“重试检测”
            """,
            comment: ""
        )
    }

    /// 尝试写偏好并启动 App，然后由调用方轮询 RPC 确认。
    static func attemptAutoConfigure() -> Result {
        guard isInstalled else {
            return Result(
                success: false,
                manualSteps: NSLocalizedString(
                    "未检测到 Transmission。点“打开下载页”安装，装好后回到下载中心点“重试检测”，App 会尝试自动开启 RPC。",
                    comment: ""
                )
            )
        }

        let wrote = writePreferences()
        if isRunning {
            // 沙盒下无法可靠地替用户重启另一个 App；配置已写入，重启后生效。
            return Result(
                success: false,
                manualSteps: wrote
                    ? NSLocalizedString(
                        "已写入 RPC 配置，但 Transmission 正在运行，需要重启后生效：\n\n\(manualSteps)",
                        comment: ""
                    )
                    : manualSteps
            )
        }

        if wrote {
            let launched = launchApp()
            return Result(success: launched, manualSteps: launched ? nil : manualSteps, didLaunchApp: launched)
        }
        return Result(success: false, manualSteps: manualSteps)
    }

    private static func writePreferences() -> Bool {
        let domain = preferenceDomain as CFString
        CFPreferencesSetValue(
            "RPC" as CFString,
            kCFBooleanTrue,
            domain,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        )
        CFPreferencesSetValue(
            "RPCPort" as CFString,
            rpcPort as CFNumber,
            domain,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        )
        // 本机访问不强制用户名密码；用户也可以在设置里自行开启。
        CFPreferencesSetValue(
            "RPCAuthorize" as CFString,
            kCFBooleanFalse,
            domain,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        )
        CFPreferencesSetValue(
            "RPCWhitelistEnabled" as CFString,
            kCFBooleanFalse,
            domain,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        )
        CFPreferencesAppSynchronize(domain)

        let rpc = CFPreferencesCopyAppValue("RPC" as CFString, domain) as? Bool
        let port = CFPreferencesCopyAppValue("RPCPort" as CFString, domain) as? Int
        return rpc == true && port == rpcPort
    }

    @discardableResult
    static func launchApp() -> Bool {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
            ?? URL(string: "file:///Applications/Transmission.app") else {
            return false
        }
        // open(_:) 是同步调用，不依赖调用方 runloop，App 和单元测试都能用。
        return NSWorkspace.shared.open(url)
    }

    @discardableResult
    static func openApp() -> Bool {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
            ?? URL(string: "file:///Applications/Transmission.app") else {
            return false
        }
        return NSWorkspace.shared.open(url)
    }
}
