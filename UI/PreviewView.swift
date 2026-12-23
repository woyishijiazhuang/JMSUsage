import AppKit

/// 拖动时显示在目标格子上的吸附预览框（半透明圆角描边）
/// 仅用 CALayer 的边框/背景绘制，不触发 NSView.draw(_:) 的 Metal 加速渲染路径。
final class PreviewView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor(calibratedWhite: 1, alpha: 0.10).cgColor
        layer?.borderColor = NSColor(calibratedWhite: 1, alpha: 0.55).cgColor
        layer?.borderWidth = 1.5
        layer?.cornerRadius = 28
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isOpaque: Bool { false }
}
