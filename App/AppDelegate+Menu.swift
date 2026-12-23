import AppKit

extension AppDelegate {

    // MARK: Autostart

    var autostartEnabled: Bool {
        FileManager.default.fileExists(atPath: launchAgentURL.path)
    }

    func xmlEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    func runLaunchctl(_ args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = args
        do {
            try p.run()
            p.waitUntilExit()
        } catch {
            log("launchctl error: \(error.localizedDescription)")
        }
    }

    func setAutostart(_ enabled: Bool) {
        let fm = FileManager.default
        let uid = getuid()
        if enabled {
            let exe = Bundle.main.executablePath ?? CommandLine.arguments[0]
            let plist = """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
            <plist version="1.0">
            <dict>
                <key>Label</key>
                <string>\(launchAgentLabel)</string>
                <key>ProgramArguments</key>
                <array>
                    <string>\(xmlEscape(exe))</string>
                </array>
                <key>RunAtLoad</key>
                <true/>
                <key>KeepAlive</key>
                <false/>
                <key>ProcessType</key>
                <string>Interactive</string>
                <key>LimitLoadToSessionType</key>
                <string>Aqua</string>
            </dict>
            </plist>
            """
            do {
                try fm.createDirectory(at: launchAgentURL.deletingLastPathComponent(),
                                       withIntermediateDirectories: true)
                try plist.write(to: launchAgentURL, atomically: true, encoding: .utf8)
            } catch {
                log("autostart write failed: \(error.localizedDescription)")
                return
            }
            runLaunchctl(["bootout", "gui/\(uid)", launchAgentURL.path])
            runLaunchctl(["bootstrap", "gui/\(uid)", launchAgentURL.path])
            log("autostart enabled exe=\(exe)")
        } else {
            runLaunchctl(["bootout", "gui/\(uid)", launchAgentURL.path])
            try? fm.removeItem(at: launchAgentURL)
            log("autostart disabled")
        }
    }

    // MARK: Menu

    func makeItem(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    func makeMenu() -> NSMenu {
        let menu = NSMenu()

        menu.addItem(makeItem("立即刷新", #selector(menuRefresh)))
        menu.addItem(makeItem("打开 JustMySocks 后台", #selector(menuOpenSite)))
        menu.addItem(makeItem("账号设置…", #selector(menuOpenAccountSettings)))

        menu.addItem(.separator())

        // 主题子菜单
        let themeParent = NSMenuItem(title: "主题", action: nil, keyEquivalent: "")
        let themeMenu = NSMenu()
        let active = currentTheme
        for t in Theme.allCases {
            let item = makeItem(t.title, #selector(menuSetTheme(_:)))
            item.representedObject = t.rawValue
            item.state = (t == active) ? .on : .off
            themeMenu.addItem(item)
        }
        themeParent.submenu = themeMenu
        menu.addItem(themeParent)

        let gridItem = makeItem("网格吸附", #selector(menuToggleGrid))
        gridItem.state = gridSnapEnabled ? .on : .off
        menu.addItem(gridItem)

        let autoItem = makeItem("开机启动", #selector(menuToggleAutostart))
        autoItem.state = autostartEnabled ? .on : .off
        menu.addItem(autoItem)

        menu.addItem(.separator())

        menu.addItem(makeItem("移回屏幕右上角", #selector(menuResetPosition)))

        menu.addItem(.separator())

        menu.addItem(makeItem("退出 JMSUsage", #selector(menuQuit)))
        return menu
    }

    @objc func menuRefresh() { refresh() }

    @objc func menuOpenSite() {
        let host = loadConfig()?.host ?? "justmysocks6.net"
        if let url = URL(string: "https://\(host)/members/clientarea.php?action=services") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc func menuOpenAccountSettings() {
        let current = loadConfig()
        let alert = NSAlert()
        alert.messageText = "JustMySocks 账号设置"
        alert.informativeText = "粘贴 JustMySocks 订阅链接即可，App 会自动提取账号信息。后台前缀地址可选，留空会自动尝试可用地址。重置 V2Ray 密码后订阅链接会变化，记得回来更新。"
        alert.alertStyle = .informational

        let width: CGFloat = 440
        let acc = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 188))

        let urlLabel = NSTextField(labelWithString: "订阅链接")
        urlLabel.frame = NSRect(x: 0, y: 166, width: width, height: 18)
        acc.addSubview(urlLabel)

        // 订阅链接很长，用可换行的多行输入框，避免单行输入框把链接截断
        let urlScroll = NSScrollView(frame: NSRect(x: 0, y: 100, width: width, height: 58))
        urlScroll.hasVerticalScroller = true
        urlScroll.autohidesScrollers = true
        urlScroll.borderType = .bezelBorder
        let urlTextView = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 58))
        urlTextView.isEditable = true
        urlTextView.isRichText = false
        urlTextView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        urlTextView.string = current?.urlString ?? ""
        urlTextView.textContainerInset = NSSize(width: 4, height: 6)
        urlTextView.isHorizontallyResizable = false
        urlTextView.isVerticallyResizable = true
        urlTextView.autoresizingMask = [.width]
        urlTextView.textContainer?.widthTracksTextView = true
        urlTextView.textContainer?.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
        urlTextView.isAutomaticQuoteSubstitutionEnabled = false
        urlTextView.isAutomaticDashSubstitutionEnabled = false
        urlTextView.isAutomaticTextReplacementEnabled = false
        urlTextView.isAutomaticSpellingCorrectionEnabled = false
        urlScroll.documentView = urlTextView
        acc.addSubview(urlScroll)

        let prefixLabel = NSTextField(labelWithString: "后台前缀地址（可选）")
        prefixLabel.frame = NSRect(x: 0, y: 78, width: width, height: 18)
        acc.addSubview(prefixLabel)

        let prefixField = NSTextField(frame: NSRect(x: 0, y: 52, width: width, height: 24))
        prefixField.placeholderString = "留空自动；例如 https://justmysocks6.net"
        prefixField.stringValue = current?.explicitPrefix.map { "https://\($0)" } ?? ""
        prefixField.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        acc.addSubview(prefixField)

        let hint = NSTextField(wrappingLabelWithString: "订阅链接需包含 service= 和 id= 参数；前缀留空时自动依次尝试 justmysocks6.net → justmysocks5.net → justmysocks.net")
        hint.frame = NSRect(x: 0, y: 6, width: width, height: 36)
        hint.font = .systemFont(ofSize: 11, weight: .regular)
        hint.textColor = .secondaryLabelColor
        hint.isEditable = false
        hint.isSelectable = false
        hint.drawsBackground = false
        hint.isBordered = false
        acc.addSubview(hint)

        alert.accessoryView = acc
        alert.addButton(withTitle: "保存")
        alert.addButton(withTitle: "取消")
        alert.window.initialFirstResponder = urlTextView

        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        guard response == .alertFirstButtonReturn else { return }

        let urlString = urlTextView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard parseSubscription(urlString) != nil else {
            let warn = NSAlert()
            warn.messageText = "订阅链接无效"
            warn.informativeText = "链接里需要包含 service= 和 id= 参数，请从 JustMySocks 后台复制完整的订阅链接。"
            warn.runModal()
            return
        }

        let prefixRaw = prefixField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        var prefixHost: String?
        if !prefixRaw.isEmpty {
            guard let h = normalizePrefixHost(prefixRaw) else {
                let warn = NSAlert()
                warn.messageText = "前缀地址无效"
                warn.informativeText = "请填写域名或完整地址，例如 https://justmysocks6.net。"
                warn.runModal()
                return
            }
            prefixHost = h
        }

        guard saveAccountConfig(urlString: urlString, prefixHost: prefixHost) else {
            let warn = NSAlert()
            warn.messageText = "保存失败"
            warn.informativeText = "无法写入 ~/.config/jms-widget/config.json，请检查目录权限。"
            warn.runModal()
            return
        }
        log("account settings saved prefix=\(prefixHost ?? "auto")")
        refresh()
    }

    @objc func menuSetTheme(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let t = Theme(rawValue: raw) else { return }
        applyTheme(t)
        log("theme set to \(t.rawValue)")
    }

    @objc func menuToggleGrid() {
        defaults.set(!gridSnapEnabled, forKey: "gridSnap")
        log("grid snap = \(gridSnapEnabled)")
    }

    @objc func menuToggleAutostart() {
        setAutostart(!autostartEnabled)
    }

    @objc func menuResetPosition() {
        positionTopRight()
    }

    @objc func menuQuit() {
        saveCurrentPosition()
        NSApp.terminate(nil)
    }
}
