import AppKit
import Foundation

// MARK: - Models

struct Usage: Codable {
    var limitBytes: Int64
    var usedBytes: Int64
    var resetDay: Int
    var fetchedAt: Date
}

struct JMSConfig {
    let service: String
    let id: String
    /// 首选 API / 后台域名（如 justmysocks5.net），nil 表示用默认顺序
    let host: String?
    /// 原始订阅链接（用于设置弹窗回填）
    let urlString: String?
}

enum FetchError: LocalizedError {
    case badStatus(Int)
    case badPayload

    var errorDescription: String? {
        switch self {
        case .badStatus(let code): return "服务器返回 HTTP \(code)"
        case .badPayload: return "返回数据格式异常"
        }
    }
}

// MARK: - Theme

enum Theme: String, CaseIterable {
    case dark
    case light
    case glass

    var title: String {
        switch self {
        case .dark: return "极夜（深色）"
        case .light: return "晨雾（浅色）"
        case .glass: return "透明玻璃（Liquid Glass）"
        }
    }
}

struct Palette {
    let drawsCard: Bool
    let cardTop: NSColor
    let cardBottom: NSColor
    let cardStroke: NSColor
    let primaryText: NSColor
    let secondaryText: NSColor
    let tertiaryText: NSColor
    let accent: NSColor
    let warn: NSColor
    let danger: NSColor
    let okDot: NSColor
    let track: NSColor
    let divider: NSColor
    let textShadow: NSShadow?
}

func palette(for theme: Theme) -> Palette {
    switch theme {
    case .dark, .glass:
        let shadow: NSShadow? = {
            guard theme == .glass else { return nil }
            let s = NSShadow()
            s.shadowColor = NSColor(calibratedWhite: 0, alpha: 0.35)
            s.shadowBlurRadius = 5
            s.shadowOffset = .zero
            return s
        }()
        return Palette(
            drawsCard: theme == .dark,
            cardTop: NSColor(calibratedRed: 0.14, green: 0.16, blue: 0.24, alpha: 0.93),
            cardBottom: NSColor(calibratedRed: 0.07, green: 0.08, blue: 0.13, alpha: 0.93),
            cardStroke: NSColor(calibratedWhite: 1, alpha: 0.10),
            primaryText: NSColor(calibratedWhite: 1, alpha: 0.97),
            secondaryText: NSColor(calibratedWhite: 1, alpha: theme == .glass ? 0.82 : 0.66),
            tertiaryText: NSColor(calibratedWhite: 1, alpha: theme == .glass ? 0.62 : 0.44),
            accent: NSColor(calibratedRed: 0.42, green: 0.56, blue: 1.00, alpha: 1),
            warn: NSColor(calibratedRed: 1.00, green: 0.66, blue: 0.26, alpha: 1),
            danger: NSColor(calibratedRed: 1.00, green: 0.38, blue: 0.38, alpha: 1),
            okDot: NSColor(calibratedRed: 0.30, green: 0.85, blue: 0.56, alpha: 1),
            track: NSColor(calibratedWhite: 1, alpha: theme == .glass ? 0.24 : 0.12),
            divider: NSColor(calibratedWhite: 1, alpha: theme == .glass ? 0.18 : 0.08),
            textShadow: shadow
        )
    case .light:
        return Palette(
            drawsCard: true,
            cardTop: NSColor(calibratedRed: 0.99, green: 0.99, blue: 1.00, alpha: 0.95),
            cardBottom: NSColor(calibratedRed: 0.90, green: 0.92, blue: 0.97, alpha: 0.95),
            cardStroke: NSColor(calibratedWhite: 0, alpha: 0.10),
            primaryText: NSColor(calibratedRed: 0.10, green: 0.11, blue: 0.16, alpha: 0.95),
            secondaryText: NSColor(calibratedRed: 0.10, green: 0.11, blue: 0.16, alpha: 0.62),
            tertiaryText: NSColor(calibratedRed: 0.10, green: 0.11, blue: 0.16, alpha: 0.42),
            accent: NSColor(calibratedRed: 0.30, green: 0.44, blue: 0.96, alpha: 1),
            warn: NSColor(calibratedRed: 0.85, green: 0.46, blue: 0.04, alpha: 1),
            danger: NSColor(calibratedRed: 0.86, green: 0.22, blue: 0.22, alpha: 1),
            okDot: NSColor(calibratedRed: 0.12, green: 0.66, blue: 0.40, alpha: 1),
            track: NSColor(calibratedWhite: 0, alpha: 0.10),
            divider: NSColor(calibratedWhite: 0, alpha: 0.08),
            textShadow: nil
        )
    }
}

// MARK: - Logging

let home = FileManager.default.homeDirectoryForCurrentUser
private let logQueue = DispatchQueue(label: "jmsusage.log")
private let logFormatter = ISO8601DateFormatter()

func log(_ message: String) {
    let line = "[\(logFormatter.string(from: Date()))] \(message)\n"
    let url = home.appendingPathComponent("Library/Logs/JMSUsage.log")
    guard let data = line.data(using: .utf8) else { return }
    logQueue.async {
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) {
            if let attrs = try? fm.attributesOfItem(atPath: url.path),
               let size = attrs[.size] as? NSNumber, size.intValue > 300_000 {
                try? data.write(to: url)
                return
            }
            if let handle = try? FileHandle(forWritingTo: url) {
                handle.seekToEndOfFile()
                handle.write(data)
                try? handle.close()
            }
        } else {
            try? data.write(to: url)
        }
    }
}

// MARK: - Config loading

/// 把用户填的前缀（如 "justmysocks5.net" 或 "https://justmysocks5.net/"）规范成纯域名
func normalizePrefixHost(_ raw: String) -> String? {
    var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !s.isEmpty else { return nil }
    if !s.contains("://") { s = "https://" + s }
    guard let comps = URLComponents(string: s), let host = comps.host, !host.isEmpty else { return nil }
    return host.lowercased()
}

/// 从 JustMySocks 订阅链接里解析 service / id，并在域名本身是 justmysocks*.net 时把它作为首选域名
func parseSubscription(_ raw: String) -> (service: String, id: String, host: String?)? {
    let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        .replacingOccurrences(of: "&amp;", with: "&")
    guard let comps = URLComponents(string: cleaned) else { return nil }
    let items = comps.queryItems ?? []
    guard let service = items.first(where: { $0.name == "service" })?.value, !service.isEmpty,
          let id = items.first(where: { $0.name == "id" })?.value, !id.isEmpty else { return nil }
    var host: String? = comps.host?.lowercased()
    if let h = host, !(h.hasPrefix("justmysocks") && h.hasSuffix(".net")) {
        host = nil // jmssub.net 之类只提供订阅内容，流量 API 在 justmysocksX.net 上
    }
    return (service, id, host)
}

/// 从 ~/.config/jms-widget/config.json 读取账号配置（支持 url 或旧格式 service/id）。
func loadConfig() -> JMSConfig? {
    let cfgURL = home.appendingPathComponent(".config/jms-widget/config.json")
    guard let data = try? Data(contentsOf: cfgURL),
          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        return nil
    }
    let prefixHost = (obj["prefix"] as? String).flatMap { normalizePrefixHost($0) }
    if let urlStr = obj["url"] as? String, let parsed = parseSubscription(urlStr) {
        return JMSConfig(service: parsed.service, id: parsed.id,
                         host: prefixHost ?? parsed.host, urlString: urlStr)
    }
    if let service = obj["service"] as? String, let id = obj["id"] as? String,
       !service.isEmpty, !id.isEmpty {
        let fallbackURL = "https://jmssub.net/members/getsub.php?service=\(service)&id=\(id)&format=clash"
        return JMSConfig(service: service, id: id, host: prefixHost, urlString: fallbackURL)
    }
    return nil
}

// MARK: - Networking

/// 依次尝试：系统代理 + 主域名 → 本地 7897 代理 + 主域名 → 备用域名。JMS 的流量计数在服务端，统计范围为整个账号。
func fetchUsage(config: JMSConfig, completion: @escaping (Result<Usage, Error>) -> Void) {
    var hosts = ["justmysocks6.net", "justmysocks5.net", "justmysocks.net"]
    if let preferred = config.host, !preferred.isEmpty {
        hosts.removeAll { $0 == preferred }
        hosts.insert(preferred, at: 0)
    }
    let proxies: [String?] = [nil, "127.0.0.1:7897"]

    func makeURL(host: String) -> URL? {
        var c = URLComponents()
        c.scheme = "https"
        c.host = host
        c.path = "/members/getbwcounter.php"
        c.queryItems = [
            URLQueryItem(name: "service", value: config.service),
            URLQueryItem(name: "id", value: config.id),
        ]
        return c.url
    }

    func attempt(hostIndex: Int, proxyIndex: Int, lastError: Error?) {
        if hostIndex >= hosts.count {
            completion(.failure(lastError ?? FetchError.badPayload))
            return
        }
        guard let url = makeURL(host: hosts[hostIndex]) else {
            attempt(hostIndex: hostIndex, proxyIndex: proxyIndex + 1, lastError: lastError)
            return
        }
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 9
        cfg.timeoutIntervalForResource = 12
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.urlCache = nil

        if proxyIndex < proxies.count, let proxy = proxies[proxyIndex],
           let colon = proxy.lastIndex(of: ":") {
            let host = String(proxy[..<colon])
            let portStr = String(proxy[proxy.index(after: colon)...])
            if let port = Int(portStr) {
                cfg.connectionProxyDictionary = [
                    "HTTPEnable": 1, "HTTPProxy": host, "HTTPPort": port,
                    "HTTPSEnable": 1, "HTTPSProxy": host, "HTTPSPort": port,
                ]
            }
        }

        let session = URLSession(configuration: cfg)
        var req = URLRequest(url: url)
        req.setValue("JMSUsageWidget/1.0", forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        func next(_ error: Error) {
            if proxyIndex + 1 < proxies.count {
                attempt(hostIndex: hostIndex, proxyIndex: proxyIndex + 1, lastError: error)
            } else {
                attempt(hostIndex: hostIndex + 1, proxyIndex: 0, lastError: error)
            }
        }

        session.dataTask(with: req) { data, resp, err in
            defer { session.finishTasksAndInvalidate() }
            let via = proxies[proxyIndex] ?? "system"
            if let err = err {
                log("fetch failed host=\(hosts[hostIndex]) via=\(via): \(err.localizedDescription)")
                next(err)
                return
            }
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200, let data = data,
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                log("bad response host=\(hosts[hostIndex]) via=\(via) code=\(code)")
                next(FetchError.badStatus(code))
                return
            }
            func toInt64(_ v: Any?) -> Int64? {
                if let n = v as? NSNumber { return n.int64Value }
                if let d = v as? Double { return Int64(d) }
                if let s = v as? String { return Int64(s) }
                return nil
            }
            guard let limit = toInt64(obj["monthly_bw_limit_b"]),
                  let used = toInt64(obj["bw_counter_b"]),
                  let day = toInt64(obj["bw_reset_day_of_month"]) else {
                log("payload missing fields host=\(hosts[hostIndex]) via=\(via)")
                next(FetchError.badPayload)
                return
            }
            log("fetch ok host=\(hosts[hostIndex]) via=\(via) used=\(used) limit=\(limit) resetDay=\(day)")
            completion(.success(Usage(limitBytes: limit, usedBytes: used, resetDay: Int(day), fetchedAt: Date())))
        }.resume()
    }

    attempt(hostIndex: 0, proxyIndex: 0, lastError: nil)
}

// MARK: - Formatting helpers

func trimNumber(_ v: Double) -> String {
    if v >= 100 { return String(format: "%.0f", v) }
    if v >= 10 { return String(format: "%.1f", v) }
    return String(format: "%.2f", v)
}

func humanParts(_ bytes: Int64) -> (String, String) {
    let b = Double(max(0, bytes))
    if b >= 1_000_000_000 { return (trimNumber(b / 1_000_000_000), "GB") }
    if b >= 1_000_000 { return (trimNumber(b / 1_000_000), "MB") }
    if b >= 1_000 { return (trimNumber(b / 1_000), "KB") }
    return ("\(bytes)", "B")
}

func human(_ bytes: Int64) -> String {
    let (n, u) = humanParts(bytes)
    return "\(n) \(u)"
}

/// 下一个重置日（洛杉矶时间）以及距离今天还有几天
func nextResetInfo(day: Int, now: Date = Date()) -> (date: Date, days: Int)? {
    guard (1...31).contains(day) else { return nil }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .current
    let today = cal.dateComponents([.year, .month, .day], from: now)
    guard var y = today.year, var m = today.month, let d = today.day else { return nil }
    if d >= day {
        m += 1
        if m > 12 { m = 1; y += 1 }
    }
    guard let monthStart = cal.date(from: DateComponents(year: y, month: m, day: 1)),
          let range = cal.range(of: .day, in: .month, for: monthStart) else { return nil }
    let dd = min(day, range.count)
    guard let target = cal.date(from: DateComponents(year: y, month: m, day: dd)) else { return nil }
    let days = cal.dateComponents([.day],
                                  from: cal.startOfDay(for: now),
                                  to: cal.startOfDay(for: target)).day ?? 0
    return (target, days)
}

// MARK: - Widget view

final class WidgetView: NSView {
    var usage: Usage?
    var errorText: String?
    var loading = false
    var theme: Theme = .dark {
        didSet { needsDisplay = true }
    }

    var onRefresh: (() -> Void)?
    var onMoveEnded: (() -> Void)?
    var onMenu: (() -> NSMenu)?
    /// 把自由位置换算成吸附后的目标位置（网格 + 屏幕边缘）
    var snapOrigin: ((NSPoint) -> NSPoint)?
    /// 拖动过程中实时回调吸附目标位置，用于显示预览框
    var onPreview: ((NSPoint) -> Void)?
    /// 开始拖动（用于打断上一次的吸附动画）
    var onDragStart: (() -> Void)?

    private var dragStartMouse: NSPoint?
    private var dragStartOrigin: NSPoint?
    private var didDrag = false
    private var isDragging = false

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: 事件

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            dragStartMouse = nil
            onRefresh?()
            return
        }
        onDragStart?()
        dragStartMouse = NSEvent.mouseLocation
        dragStartOrigin = window?.frame.origin
        didDrag = false
        isDragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let startMouse = dragStartMouse, let startOrigin = dragStartOrigin, let win = window else { return }
        let current = NSEvent.mouseLocation
        let free = NSPoint(x: startOrigin.x + (current.x - startMouse.x),
                           y: startOrigin.y + (current.y - startMouse.y))
        didDrag = true
        if !isDragging {
            isDragging = true
            needsDisplay = true
        }
        // 拖动时自由跟手，不吸附；同时在目标格子显示吸附预览框
        win.setFrameOrigin(free)
        let target = snapOrigin?(free) ?? free
        onPreview?(target)
    }

    override func mouseUp(with event: NSEvent) {
        let moved = didDrag
        dragStartMouse = nil
        dragStartOrigin = nil
        didDrag = false
        if isDragging {
            isDragging = false
            needsDisplay = true
        }
        if moved { onMoveEnded?() }
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let menu = onMenu?() else { return }
        let pt = convert(event.locationInWindow, from: nil)
        menu.popUp(positioning: nil, at: pt, in: self)
    }

    // MARK: 绘制

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let p = palette(for: theme)
        let bounds = self.bounds
        let card = bounds.insetBy(dx: 1, dy: 1)
        let path = NSBezierPath(roundedRect: card, xRadius: 28, yRadius: 28)

        if p.drawsCard, let grad = NSGradient(colors: [p.cardTop, p.cardBottom]) {
            grad.draw(in: path, angle: -90)
        }
        (isDragging ? p.accent.withAlphaComponent(0.75) : p.cardStroke).setStroke()
        path.lineWidth = isDragging ? 1.5 : 1
        path.stroke()

        let W = bounds.width

        // 状态点
        let dotColor: NSColor
        if loading {
            dotColor = p.warn
        } else if errorText != nil {
            dotColor = (usage == nil) ? p.danger : p.warn
        } else {
            dotColor = p.okDot
        }
        dotColor.setFill()
        NSBezierPath(ovalIn: NSRect(x: 16, y: 16.5, width: 7, height: 7)).fill()

        // 标题
        drawText("JustMySocks", at: NSPoint(x: 29, y: 12),
                 font: .systemFont(ofSize: 13, weight: .semibold), color: p.primaryText)

        if let usage = usage {
            drawData(usage, width: W, palette: p)
        } else {
            drawEmptyState(width: W, palette: p)
        }
    }

    // 版式对照 macOS 桌面原生小组件实测：Medium 344×164pt，边距 16pt，圆角 28pt，最小字号 11pt
    private func drawData(_ usage: Usage, width W: CGFloat, palette p: Palette) {
        let pad: CGFloat = 16
        let rightEdge = W - pad

        // 右上：套餐总量
        drawRightText("\(human(usage.limitBytes)) / 月", rightX: rightEdge, y: 13,
                      font: .systemFont(ofSize: 11.5, weight: .medium), color: p.secondaryText)

        // 已用大数字
        let (num, unit) = humanParts(usage.usedBytes)
        let bigFont = NSFont.monospacedDigitSystemFont(ofSize: 32, weight: .bold)
        let bigAttrs = textAttributes(font: bigFont, color: p.primaryText)
        (num as NSString).draw(at: NSPoint(x: pad, y: 30), withAttributes: bigAttrs)
        let numW = (num as NSString).size(withAttributes: bigAttrs).width
        drawText(unit, at: NSPoint(x: pad + numW + 6, y: 47.5),
                 font: .systemFont(ofSize: 13, weight: .medium), color: p.secondaryText)
        let unitW = textWidth(unit, font: .systemFont(ofSize: 13, weight: .medium))
        drawText("已用", at: NSPoint(x: pad + numW + 6 + unitW + 6, y: 47.5),
                 font: .systemFont(ofSize: 13, weight: .regular), color: p.tertiaryText)

        let pct: Double = usage.limitBytes > 0
            ? min(max(Double(usage.usedBytes) / Double(usage.limitBytes), 0), 1)
            : 0
        let pctText = pct * 100 < 1
            ? String(format: "%.2f%%", pct * 100)
            : String(format: "%.1f%%", pct * 100)
        drawRightText(pctText, rightX: rightEdge, y: 48,
                      font: .monospacedDigitSystemFont(ofSize: 12, weight: .medium),
                      color: pct >= 0.95 ? p.danger : (pct >= 0.8 ? p.warn : p.secondaryText))

        // 进度条
        let barX = pad, barY: CGFloat = 84, barW = W - pad * 2, barH: CGFloat = 7
        let track = NSBezierPath(roundedRect: NSRect(x: barX, y: barY, width: barW, height: barH),
                                 xRadius: 3.5, yRadius: 3.5)
        p.track.setFill()
        track.fill()
        if pct > 0 {
            let fw = min(barW, max(barH, barW * CGFloat(pct)))
            let fill = NSBezierPath(roundedRect: NSRect(x: barX, y: barY, width: fw, height: barH),
                                    xRadius: 3.5, yRadius: 3.5)
            let barColor: NSColor = pct >= 0.95 ? p.danger : (pct >= 0.8 ? p.warn : p.accent)
            barColor.setFill()
            fill.fill()
        }

        // 剩余 & 重置日
        let remaining = max(0, usage.limitBytes - usage.usedBytes)
        let remainingText: String
        if remaining >= 100_000_000_000 && remaining < 1_000_000_000_000 {
            remainingText = String(format: "剩余 %.1f GB", Double(remaining) / 1_000_000_000)
        } else {
            remainingText = "剩余 \(human(remaining))"
        }
        drawText(remainingText, at: NSPoint(x: pad, y: 98),
                 font: .systemFont(ofSize: 12.5, weight: .medium),
                 color: pct >= 0.9 ? p.warn : p.secondaryText)

        var resetText = "每月 \(usage.resetDay) 日重置"
        if let info = nextResetInfo(day: usage.resetDay) {
            resetText += " · \(info.days) 天后"
        }
        drawRightText(resetText, rightX: rightEdge, y: 99.5,
                      font: .systemFont(ofSize: 12, weight: .regular), color: p.secondaryText)

        // 分隔线
        p.divider.setFill()
        NSRect(x: pad, y: 124, width: W - pad * 2, height: 1).fill()

        // 底部状态（HIG：字号不小于 11pt）
        let footerFont = NSFont.systemFont(ofSize: 11, weight: .regular)
        let timeText = Self.timeFormatter.string(from: usage.fetchedAt)
        if let err = errorText {
            drawText("更新失败（\(err)）· 显示 \(timeText) 的数据", at: NSPoint(x: pad, y: 131.5),
                     font: footerFont, color: p.warn)
        } else if loading {
            drawText("正在刷新… · 上次 \(timeText)", at: NSPoint(x: pad, y: 131.5),
                     font: footerFont, color: p.tertiaryText)
        } else {
            drawText("更新于 \(timeText)", at: NSPoint(x: pad, y: 131.5),
                     font: footerFont, color: p.tertiaryText)
        }
        drawRightText("双击刷新 · 右键菜单", rightX: rightEdge, y: 131.5,
                      font: footerFont, color: p.tertiaryText)
    }

    private func drawEmptyState(width W: CGFloat, palette p: Palette) {
        if loading {
            drawCentered("正在获取流量数据…", y: 64,
                         font: .systemFont(ofSize: 14, weight: .medium), color: p.secondaryText, width: W)
            drawCentered("首次加载约需几秒", y: 88,
                         font: .systemFont(ofSize: 11, weight: .regular), color: p.tertiaryText, width: W)
        } else {
            drawCentered("暂时拿不到流量数据", y: 56,
                         font: .systemFont(ofSize: 14, weight: .medium), color: p.primaryText, width: W)
            if let err = errorText {
                drawCentered(err, y: 80,
                             font: .systemFont(ofSize: 11, weight: .regular), color: p.secondaryText, width: W)
            }
            drawCentered("双击重试 · 右键菜单", y: 104,
                         font: .systemFont(ofSize: 11, weight: .regular), color: p.tertiaryText, width: W)
        }
    }

    // MARK: 文本工具

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    private func textAttributes(font: NSFont, color: NSColor) -> [NSAttributedString.Key: Any] {
        var attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        if let shadow = palette(for: theme).textShadow {
            attrs[.shadow] = shadow
        }
        return attrs
    }

    private func drawText(_ string: String, at point: NSPoint, font: NSFont, color: NSColor) {
        (string as NSString).draw(at: point, withAttributes: textAttributes(font: font, color: color))
    }

    private func textWidth(_ string: String, font: NSFont) -> CGFloat {
        (string as NSString).size(withAttributes: [.font: font]).width
    }

    private func drawRightText(_ string: String, rightX: CGFloat, y: CGFloat, font: NSFont, color: NSColor) {
        let w = textWidth(string, font: font)
        drawText(string, at: NSPoint(x: rightX - w, y: y), font: font, color: color)
    }

    private func drawCentered(_ string: String, y: CGFloat, font: NSFont, color: NSColor, width W: CGFloat) {
        let w = textWidth(string, font: font)
        drawText(string, at: NSPoint(x: (W - w) / 2, y: y), font: font, color: color)
    }
}

// MARK: - Window

/// 拖动时显示在目标格子上的吸附预览框（半透明圆角描边，像原生小组件拖拽时的占位）
final class PreviewView: NSView {
    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let rect = bounds.insetBy(dx: 1.5, dy: 1.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 28, yRadius: 28)
        NSColor(calibratedWhite: 1, alpha: 0.10).setFill()
        path.fill()
        NSColor(calibratedWhite: 1, alpha: 0.55).setStroke()
        path.lineWidth = 1.5
        path.stroke()
    }
}

// MARK: - App delegate

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    private var view: WidgetView!
    private var glassView: NSView?
    private var fallbackEffect: NSVisualEffectView?
    private var previewWindow: NSWindow!
    private var previewView: PreviewView!
    private var refreshTimer: Timer?
    private var snapTimer: Timer?
    private var snapStartTime: CFTimeInterval = 0
    private var snapFrom: NSPoint = .zero
    private var snapTo: NSPoint = .zero
    private let snapDuration: CFTimeInterval = 0.18
    private let defaults = UserDefaults.standard
    // macOS 桌面原生小组件实测尺寸：小格 164×164、间距 16pt，Medium = 164×2 + 16 = 344 × 164pt
    private let W: CGFloat = 344
    private let H: CGFloat = 164

    private let launchAgentLabel = "com.jmsusage.widget"
    private var launchAgentURL: URL {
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

    @objc private func handleWake() {
        refresh()
    }

    // MARK: Window

    private func setupWindow() {
        let rect = NSRect(x: 0, y: 0, width: W, height: H)
        window = JMSMakeWidgetWindow(rect)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        // 桌面层：盖在桌面图标之上、普通窗口之下（像系统桌面小组件一样）
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.isMovableByWindowBackground = false

        let container = NSView(frame: rect)
        container.autoresizingMask = [.width, .height]
        window.contentView = container

        // 玻璃背景层（仅“磨砂玻璃”主题 / 显示桌面时显示）
        // 优先使用 macOS 26+ 的 NSGlassEffectView（原生 Liquid Glass，style 1 = clear）
        if let g = JMSMakeGlassView(rect, 1, 28) as? NSView {
            g.translatesAutoresizingMaskIntoConstraints = false
            g.isHidden = true
            container.addSubview(g)
            NSLayoutConstraint.activate([
                g.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                g.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                g.topAnchor.constraint(equalTo: container.topAnchor),
                g.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            ])
            glassView = g
        } else {
            // 旧系统回退：NSVisualEffectView 毛玻璃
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
            ev.isHidden = true
            container.addSubview(ev)
            NSLayoutConstraint.activate([
                ev.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 1),
                ev.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -1),
                ev.topAnchor.constraint(equalTo: container.topAnchor, constant: 1),
                ev.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -1),
            ])
            fallbackEffect = ev
        }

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

    private func showPreview(at origin: NSPoint) {
        guard let previewWindow = previewWindow else { return }
        previewWindow.setFrameOrigin(origin)
        if !previewWindow.isVisible {
            previewWindow.orderFrontRegardless()
            previewWindow.order(.below, relativeTo: window.windowNumber)
        }
    }

    private func hidePreview() {
        previewWindow?.orderOut(nil)
    }

    private func restorePosition() {
        if let xs = defaults.object(forKey: "originX") as? Double,
           let ys = defaults.object(forKey: "originY") as? Double {
            let p = NSPoint(x: xs, y: ys)
            let frame = NSRect(origin: p, size: NSSize(width: W, height: H))
            let visible = NSScreen.screens.contains { $0.visibleFrame.insetBy(dx: -40, dy: -40).intersects(frame) }
            if visible {
                // 尺寸或屏幕变化后，把旧位置夹回屏幕内并对齐网格
                let snapped = snappedOrigin(p)
                window.setFrameOrigin(snapped)
                savePosition(snapped)
                return
            }
        }
        positionTopRight()
    }

    private func positionTopRight() {
        cancelSnapAnimation()
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let vf = screen.visibleFrame
        window.setFrameOrigin(NSPoint(x: vf.maxX - W - 16, y: vf.maxY - H - 16))
        saveCurrentPosition()
    }

    private func saveCurrentPosition() {
        guard let origin = window?.frame.origin else { return }
        savePosition(origin)
    }

    private func savePosition(_ origin: NSPoint) {
        defaults.set(Double(origin.x), forKey: "originX")
        defaults.set(Double(origin.y), forKey: "originY")
    }

    /// 把任意位置换算成吸附后的位置：24pt 网格 + 距屏幕边缘 24pt 内磁吸，并保证不出可见区域
    private func snappedOrigin(_ free: NSPoint) -> NSPoint {
        var origin = free
        let frame = NSRect(origin: origin, size: NSSize(width: W, height: H))

        // 找与卡片重叠面积最大的屏幕
        var bestScreen: NSScreen?
        var bestArea: CGFloat = -1
        for s in NSScreen.screens {
            let inter = s.visibleFrame.intersection(frame)
            let area = inter.isNull ? 0 : inter.width * inter.height
            if area > bestArea { bestArea = area; bestScreen = s }
        }
        guard let vf = (bestScreen ?? NSScreen.main)?.visibleFrame else { return origin }

        let margin: CGFloat = 16
        let minX = vf.minX + margin
        let maxX = vf.maxX - W - margin
        let minY = vf.minY + margin
        let maxY = vf.maxY - H - margin

        if gridSnapEnabled {
            // 与 macOS 原生小组件一致的格子：164pt 小格 + 16pt 间距 = 180pt 步进，从左上角开始排
            let pitch: CGFloat = 180
            origin.x = round((origin.x - minX) / pitch) * pitch + minX
            let row = round((maxY - origin.y) / pitch)
            origin.y = maxY - row * pitch
        }

        // 靠近屏幕边缘时磁吸到边距
        let edge: CGFloat = 24
        if abs(origin.x - minX) <= edge { origin.x = minX }
        if abs(origin.x - maxX) <= edge { origin.x = maxX }
        if abs(origin.y - minY) <= edge { origin.y = minY }
        if abs(origin.y - maxY) <= edge { origin.y = maxY }

        // 保证不跑出可见区域
        origin.x = min(max(origin.x, minX), maxX)
        origin.y = min(max(origin.y, minY), maxY)
        return origin
    }

    /// 松手后：隐藏预览框，动画吸附到目标格子，并记住位置
    private func snapAndSavePosition() {
        hidePreview()
        guard let win = window else { return }
        let current = win.frame.origin
        let origin = snappedOrigin(current)
        if origin != current {
            animateWindow(from: current, to: origin)
            log("snap (\(Int(current.x)),\(Int(current.y))) -> (\(Int(origin.x)),\(Int(origin.y)))")
        }
        savePosition(origin)
    }

    /// 自己驱动帧动画（NSWindow.animator 在桌面层无边框窗口上不生效）
    private func animateWindow(from: NSPoint, to: NSPoint) {
        cancelSnapAnimation()
        snapFrom = from
        snapTo = to
        snapStartTime = CFAbsoluteTimeGetCurrent()
        let timer = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
            self?.stepSnapAnimation()
        }
        RunLoop.main.add(timer, forMode: .common)
        snapTimer = timer
    }

    private func stepSnapAnimation() {
        guard let win = window else {
            cancelSnapAnimation()
            return
        }
        let elapsed = CFAbsoluteTimeGetCurrent() - snapStartTime
        let progress = min(1.0, max(0.0, elapsed / snapDuration))
        let eased = 1.0 - pow(1.0 - progress, 3.0) // easeOutCubic
        let x = snapFrom.x + CGFloat(eased) * (snapTo.x - snapFrom.x)
        let y = snapFrom.y + CGFloat(eased) * (snapTo.y - snapFrom.y)
        if progress >= 1.0 {
            win.setFrameOrigin(snapTo)
            cancelSnapAnimation()
        } else {
            win.setFrameOrigin(NSPoint(x: x, y: y))
        }
    }

    private func cancelSnapAnimation() {
        snapTimer?.invalidate()
        snapTimer = nil
    }

    // MARK: Preferences

    private var currentTheme: Theme {
        if let raw = defaults.string(forKey: "theme"), let t = Theme(rawValue: raw) { return t }
        return .dark
    }

    private var gridSnapEnabled: Bool {
        defaults.object(forKey: "gridSnap") as? Bool ?? true
    }

    private func applyTheme(_ theme: Theme) {
        defaults.set(theme.rawValue, forKey: "theme")
        view.theme = theme
        glassView?.isHidden = (theme != .glass)
        fallbackEffect?.isHidden = (theme != .glass)
        view.needsDisplay = true
    }

    // MARK: Autostart

    private var autostartEnabled: Bool {
        FileManager.default.fileExists(atPath: launchAgentURL.path)
    }

    private func xmlEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    private func runLaunchctl(_ args: [String]) {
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

    private func setAutostart(_ enabled: Bool) {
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

    private func makeItem(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    private func makeMenu() -> NSMenu {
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

    @objc private func menuRefresh() { refresh() }

    @objc private func menuOpenSite() {
        let host = loadConfig()?.host ?? "justmysocks6.net"
        if let url = URL(string: "https://\(host)/members/clientarea.php?action=services") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func menuOpenAccountSettings() {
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
        prefixField.stringValue = current?.host.map { "https://\($0)" } ?? ""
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

    private func saveAccountConfig(urlString: String, prefixHost: String?) -> Bool {
        let dir = home.appendingPathComponent(".config/jms-widget", isDirectory: true)
        let url = dir.appendingPathComponent("config.json")
        var obj: [String: String] = ["url": urlString]
        if let prefixHost = prefixHost, !prefixHost.isEmpty {
            obj["prefix"] = "https://\(prefixHost)"
        }
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let data = try JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: url, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            return true
        } catch {
            log("save config failed: \(error.localizedDescription)")
            return false
        }
    }

    @objc private func menuSetTheme(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let t = Theme(rawValue: raw) else { return }
        applyTheme(t)
        log("theme set to \(t.rawValue)")
    }

    @objc private func menuToggleGrid() {
        defaults.set(!gridSnapEnabled, forKey: "gridSnap")
        log("grid snap = \(gridSnapEnabled)")
    }

    @objc private func menuToggleAutostart() {
        setAutostart(!autostartEnabled)
    }

    @objc private func menuResetPosition() {
        positionTopRight()
    }

    @objc private func menuQuit() {
        saveCurrentPosition()
        NSApp.terminate(nil)
    }

    // MARK: Data

    private func refresh() {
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

    private func saveCache(_ u: Usage) {
        defaults.set(Double(u.limitBytes), forKey: "cache.limit")
        defaults.set(Double(u.usedBytes), forKey: "cache.used")
        defaults.set(u.resetDay, forKey: "cache.resetDay")
        defaults.set(u.fetchedAt.timeIntervalSince1970, forKey: "cache.fetchedAt")
    }

    private func loadCached() {
        guard defaults.object(forKey: "cache.fetchedAt") != nil else { return }
        let limit = Int64(defaults.double(forKey: "cache.limit"))
        let used = Int64(defaults.double(forKey: "cache.used"))
        let day = defaults.integer(forKey: "cache.resetDay")
        let t = defaults.double(forKey: "cache.fetchedAt")
        guard day > 0, limit > 0, t > 0 else { return }
        view.usage = Usage(limitBytes: limit, usedBytes: used, resetDay: day,
                           fetchedAt: Date(timeIntervalSince1970: t))
    }
}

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
