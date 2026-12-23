import AppKit

extension AppDelegate {

    func showPreview(at origin: NSPoint) {
        guard let previewWindow = previewWindow else { return }
        previewWindow.setFrameOrigin(origin)
        if !previewWindow.isVisible {
            previewWindow.orderFrontRegardless()
            previewWindow.order(.below, relativeTo: window.windowNumber)
        }
    }

    func hidePreview() {
        previewWindow?.orderOut(nil)
    }

    func restorePosition() {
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

    func positionTopRight() {
        cancelSnapAnimation()
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let vf = screen.visibleFrame
        window.setFrameOrigin(NSPoint(x: vf.maxX - W - 16, y: vf.maxY - H - 16))
        saveCurrentPosition()
    }

    func saveCurrentPosition() {
        guard let origin = window?.frame.origin else { return }
        savePosition(origin)
    }

    func savePosition(_ origin: NSPoint) {
        defaults.set(Double(origin.x), forKey: "originX")
        defaults.set(Double(origin.y), forKey: "originY")
    }

    /// 把任意位置换算成吸附后的位置：180pt 网格 + 距屏幕边缘 24pt 内磁吸，并保证不出可见区域
    func snappedOrigin(_ free: NSPoint) -> NSPoint {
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
    func snapAndSavePosition() {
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
    func animateWindow(from: NSPoint, to: NSPoint) {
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

    func stepSnapAnimation() {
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

    func cancelSnapAnimation() {
        snapTimer?.invalidate()
        snapTimer = nil
    }
}
