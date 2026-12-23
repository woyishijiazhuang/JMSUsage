import AppKit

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
