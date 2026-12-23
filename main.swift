import AppKit

// MARK: - Entry point

// 单实例：开机自启 + 手动打开时避免出现两个卡片
let myPID = ProcessInfo.processInfo.processIdentifier
if NSRunningApplication.runningApplications(withBundleIdentifier: "com.jmsusage.widget")
    .contains(where: { $0.processIdentifier != myPID }) {
    exit(0)
}

let app = NSApplication.shared
let appDelegate = AppDelegate()
app.delegate = appDelegate
app.setActivationPolicy(.accessory)
app.run()
