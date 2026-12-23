import AppKit

final class WidgetView: NSView {
    var usage: Usage?
    var errorText: String?
    var loading = false
    var theme: Theme = .dark {
        didSet {
            activePalette = palette(for: theme)
            needsDisplay = true
        }
    }
    private var activePalette: Palette = palette(for: .dark)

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
        } else if let u = usage, isDataStale(u.fetchedAt) {
            dotColor = p.warn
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

    // MARK: 文本工具

    static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    func textAttributes(font: NSFont, color: NSColor) -> [NSAttributedString.Key: Any] {
        var attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        if let shadow = activePalette.textShadow {
            attrs[.shadow] = shadow
        }
        return attrs
    }

    func centeredWrappedAttributes(font: NSFont, color: NSColor) -> [NSAttributedString.Key: Any] {
        var attrs = textAttributes(font: font, color: color)
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byWordWrapping
        attrs[.paragraphStyle] = style
        return attrs
    }

    func drawSingleLineTruncated(_ string: String, in rect: NSRect, font: NSFont, color: NSColor) {
        var attrs = textAttributes(font: font, color: color)
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        attrs[.paragraphStyle] = style
        (string as NSString).draw(in: rect, withAttributes: attrs)
    }

    func drawText(_ string: String, at point: NSPoint, font: NSFont, color: NSColor) {
        (string as NSString).draw(at: point, withAttributes: textAttributes(font: font, color: color))
    }

    func textWidth(_ string: String, font: NSFont) -> CGFloat {
        (string as NSString).size(withAttributes: [.font: font]).width
    }

    func drawRightText(_ string: String, rightX: CGFloat, y: CGFloat, font: NSFont, color: NSColor) {
        let w = textWidth(string, font: font)
        drawText(string, at: NSPoint(x: rightX - w, y: y), font: font, color: color)
    }

    func drawCentered(_ string: String, y: CGFloat, font: NSFont, color: NSColor, width W: CGFloat) {
        let w = textWidth(string, font: font)
        drawText(string, at: NSPoint(x: (W - w) / 2, y: y), font: font, color: color)
    }
}
