import AppKit

extension WidgetView {

    // 版式对照 macOS 桌面原生小组件实测：Medium 344×164pt，边距 16pt，圆角 28pt，最小字号 11pt
    func drawData(_ usage: Usage, width W: CGFloat, palette p: Palette) {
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
        let unitFont = NSFont.systemFont(ofSize: 13, weight: .medium)
        drawText(unit, at: NSPoint(x: pad + numW + 6, y: 47.5),
                 font: unitFont, color: p.secondaryText)
        let unitW = textWidth(unit, font: unitFont)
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
        let footerRect = NSRect(x: pad, y: 131.5, width: W - pad * 2, height: 18)
        let timeText = Self.timeFormatter.string(from: usage.fetchedAt)
        if let err = errorText {
            drawSingleLineTruncated("更新失败（\(err)）· 显示 \(timeText) 的数据", in: footerRect,
                                    font: footerFont, color: p.warn)
        } else if loading {
            drawSingleLineTruncated("正在刷新… · 上次 \(timeText)", in: footerRect,
                                    font: footerFont, color: p.tertiaryText)
        } else if isDataStale(usage.fetchedAt) {
            drawSingleLineTruncated("已超过 15 分钟未更新 · 上次 \(timeText)", in: footerRect,
                                    font: footerFont, color: p.warn)
        } else {
            drawSingleLineTruncated("更新于 \(timeText)", in: footerRect,
                                    font: footerFont, color: p.tertiaryText)
        }
    }

    func drawEmptyState(width W: CGFloat, palette p: Palette) {
        let H = bounds.height
        let pad: CGFloat = 16
        if loading {
            drawCentered("正在获取流量数据…", y: 64,
                         font: .systemFont(ofSize: 14, weight: .medium), color: p.secondaryText, width: W)
            drawCentered("首次加载约需几秒", y: 88,
                         font: .systemFont(ofSize: 11, weight: .regular), color: p.tertiaryText, width: W)
        } else {
            let maxW = max(60, W - pad * 2)
            let titleFont = NSFont.systemFont(ofSize: 14, weight: .medium)
            let errFont = NSFont.systemFont(ofSize: 11, weight: .regular)
            let hintFont = NSFont.systemFont(ofSize: 11, weight: .regular)
            if let err = errorText, !err.isEmpty {
                let errAttrs = centeredWrappedAttributes(font: errFont, color: p.secondaryText)
                let errH = min(H - 84, ceil((err as NSString).boundingRect(
                    with: NSSize(width: maxW, height: .greatestFiniteMagnitude),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    attributes: errAttrs
                ).height))
                let totalH = 19 + 6 + errH + 8 + 15
                let topY = max(36, (H - totalH) / 2 + 4)
                drawCentered("暂时拿不到流量数据", y: topY, font: titleFont, color: p.primaryText, width: W)
                (err as NSString).draw(
                    in: NSRect(x: pad, y: topY + 25, width: maxW, height: max(16, errH)),
                    withAttributes: errAttrs
                )
                drawCentered("双击重试", y: min(H - 24, topY + 25 + errH + 8), font: hintFont, color: p.tertiaryText, width: W)
            } else {
                drawCentered("暂时拿不到流量数据", y: 62, font: titleFont, color: p.primaryText, width: W)
                drawCentered("双击重试", y: 88, font: hintFont, color: p.tertiaryText, width: W)
            }
        }
    }

}
