import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    var view: WidgetView!
    var glassView: NSView?
    var fallbackEffect: NSVisualEffectView?
    var previewWindow: NSWindow!
    var previewView: PreviewView!
    var refreshTimer: Timer?
    var snapTimer: Timer?
    var snapStartTime: CFTimeInterval = 0
    var snapFrom: NSPoint = .zero
    var snapTo: NSPoint = .zero
    let snapDuration: CFTimeInterval = 0.18
    let defaults = UserDefaults.standard
    // macOS 桌面原生小组件实测尺寸：小格 164×164、间距 16pt，Medium = 164×2 + 16 = 344 × 164pt
    let W: CGFloat = 344
    let H: CGFloat = 164

    let launchAgentLabel = "com.jmsusage.widget"
    var launchAgentURL: URL {
        home.appendingPathComponent("Library/LaunchAgents/\(launchAgentLabel).plist")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupWindow()
        applyTheme(currentTheme)
        loadCached()
        refresh()

        let rt = Timer(timeInterval: 300, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(rt, forMode: .common)
        refreshTimer = rt

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(handleWake),
            name: NSWorkspace.didWakeNotification, object: nil
        )
        log("app launched theme=\(currentTheme.rawValue) grid=\(gridSnapEnabled) glass=\(glassView != nil)")
    }

    func applicationWillTerminate(_ notification: Notification) {
        saveCurrentPosition()
    }

    @objc func handleWake() {
        refresh()
    }

    // MARK: Window

    func setupWindow() {
        let rect = NSRect(x: 0, y: 0, width: W, height: H)
        window = JMSMakeWidgetWindow(rect)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        // 桌面层：盖在桌面图标之上、普通窗口之下（像系统桌面小组件一样）
        // 与系统原生桌面小组件同层，避免被 macOS 27 菜单栏下方的 underbelly 窗口（低一层）遮住产生“头部阴影”
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 2)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.isMovableByWindowBackground = false

        let container = NSView(frame: rect)
        container.autoresizingMask = [.width, .height]
        window.contentView = container

        view = WidgetView(frame: rect)
        view.autoresizingMask = [.width, .height]
        view.onRefresh = { [weak self] in self?.refresh() }
        view.onMoveEnded = { [weak self] in self?.snapAndSavePosition() }
        view.onMenu = { [weak self] in self?.makeMenu() ?? NSMenu() }
        view.snapOrigin = { [weak self] free in self?.snappedOrigin(free) ?? free }
        view.onPreview = { [weak self] target in self?.showPreview(at: target) }
        view.onDragStart = { [weak self] in self?.cancelSnapAnimation() }
        container.addSubview(view)

        // 吸附预览框窗口（默认隐藏，拖动时出现在目标格子，位于卡片下方）
        previewWindow = NSWindow(contentRect: rect, styleMask: [.borderless],
                                 backing: .buffered, defer: false)
        previewWindow.isOpaque = false
        previewWindow.backgroundColor = .clear
        previewWindow.hasShadow = false
        previewWindow.level = window.level
        previewWindow.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        previewWindow.hidesOnDeactivate = false
        previewWindow.isReleasedWhenClosed = false
        previewWindow.ignoresMouseEvents = true
        previewView = PreviewView(frame: rect)
        previewView.autoresizingMask = [.width, .height]
        previewWindow.contentView = previewView

        restorePosition()
        window.orderFrontRegardless()
    }

    // MARK: Preferences

    var currentTheme: Theme {
        if let raw = defaults.string(forKey: "theme"), let t = Theme(rawValue: raw) { return t }
        return .dark
    }

    var gridSnapEnabled: Bool {
        defaults.object(forKey: "gridSnap") as? Bool ?? true
    }

    func applyTheme(_ theme: Theme) {
        defaults.set(theme.rawValue, forKey: "theme")
        view.theme = theme
        if theme == .glass {
            ensureGlassBackdrop()
            glassView?.isHidden = false
            fallbackEffect?.isHidden = false
        } else {
            removeGlassBackdrop()
        }
        view.needsDisplay = true
    }

    /// 仅在透明玻璃主题时创建 NSGlassEffectView；普通主题不实例化这套视图。
    private func ensureGlassBackdrop() {
        guard glassView == nil, fallbackEffect == nil,
              let container = window.contentView, let hostView = view else { return }
        let rect = container.bounds
        if let g = JMSMakeGlassView(rect, 1, 28) {
            g.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(g, positioned: .below, relativeTo: hostView)
            NSLayoutConstraint.activate([
                g.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                g.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                g.topAnchor.constraint(equalTo: container.topAnchor),
                g.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            ])
            glassView = g
        } else {
            let ev = NSVisualEffectView(frame: rect)
            ev.translatesAutoresizingMaskIntoConstraints = false
            ev.material = .underWindowBackground
            ev.blendingMode = .behindWindow
            ev.state = .active
            ev.appearance = NSAppearance(named: .darkAqua)
            ev.isEmphasized = true
            ev.wantsLayer = true
            ev.layer?.cornerRadius = 28
            ev.layer?.cornerCurve = .continuous
            ev.layer?.masksToBounds = true
            container.addSubview(ev, positioned: .below, relativeTo: hostView)
            NSLayoutConstraint.activate([
                ev.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 1),
                ev.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -1),
                ev.topAnchor.constraint(equalTo: container.topAnchor, constant: 1),
                ev.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -1),
            ])
            fallbackEffect = ev
        }
    }

    /// 切到普通主题时移除并释放玻璃视图。
    private func removeGlassBackdrop() {
        glassView?.removeFromSuperview()
        glassView = nil
        fallbackEffect?.removeFromSuperview()
        fallbackEffect = nil
    }

    // MARK: Data

    func refresh() {
        guard let config = loadConfig() else {
            view.loading = false
            view.errorText = "尚未配置账号，请在右键菜单「账号设置…」里粘贴订阅链接"
            view.needsDisplay = true
            log("config not found")
            return
        }
        if view.loading { return }
        view.loading = true
        view.needsDisplay = true
        fetchUsage(config: config) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.view.loading = false
                switch result {
                case .success(let usage):
                    self.view.usage = usage
                    self.view.errorText = nil
                    self.saveCache(usage)
                case .failure(let err):
                    self.view.errorText = err.localizedDescription
                }
                self.view.needsDisplay = true
            }
        }
    }

    func saveCache(_ u: Usage) {
        defaults.set(NSNumber(value: u.limitBytes), forKey: "cache.limit")
        defaults.set(NSNumber(value: u.usedBytes), forKey: "cache.used")
        defaults.set(u.resetDay, forKey: "cache.resetDay")
        defaults.set(u.fetchedAt.timeIntervalSince1970, forKey: "cache.fetchedAt")
    }

    func loadCached() {
        guard defaults.object(forKey: "cache.fetchedAt") != nil else { return }
        let limit = (defaults.object(forKey: "cache.limit") as? NSNumber)?.int64Value ?? 0
        let used = (defaults.object(forKey: "cache.used") as? NSNumber)?.int64Value ?? 0
        let day = defaults.integer(forKey: "cache.resetDay")
        let t = defaults.double(forKey: "cache.fetchedAt")
        guard (1...31).contains(day), limit > 0, used >= 0, t > 0 else { return }
        view.usage = Usage(limitBytes: limit, usedBytes: used, resetDay: day,
                           fetchedAt: Date(timeIntervalSince1970: t))
    }
}
