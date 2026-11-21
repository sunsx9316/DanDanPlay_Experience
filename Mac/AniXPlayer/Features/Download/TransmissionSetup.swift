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
            1. 打开 Transmission → 设置/偏好设置 → 远程
            2. 勾选“允许远程访问”，端口填 9091
            3. 如果勾选了“需要验证”，把用户名/密码填到下载设置的 RPC 栏
            4. 回到下载中心点“重试检测”

            也可以在终端执行：
            defaults write org.m0k.transmission RPC -bool true
            defaults write org.m0k.transmission RPCPort -int 9091
            osascript -e 'quit app "Transmission"'; open -a Transmission
            """,
            comment: ""
        )
    }

    static var manualCommand: String {
        """
        defaults write org.m0k.transmission RPC -bool true
        defaults write org.m0k.transmission RPCPort -int 9091
        osascript -e 'quit app "Transmission"'; open -a Transmission
        """
    }

    /// 尝试写偏好并启动 App，然后由调用方轮询 RPC 确认。
    static func attemptAutoConfigure() -> Result {
        guard isInstalled else {
            return Result(
                success: false,
                manualSteps: NSLocalizedString(
                    "未检测到 Transmission。可以安装后重试：\nbrew install --cask transmission\n或从 https://transmissionbt.com 下载。也可以先在设置里切换到内置内核。",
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
