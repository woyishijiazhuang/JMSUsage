import Foundation

// MARK: - Formatting helpers

func trimNumber(_ v: Double) -> String {
    if v >= 100 { return String(format: "%.0f", v) }
    if v >= 10 { return String(format: "%.1f", v) }
    return String(format: "%.2f", v)
}

private let laCalendar: Calendar = {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .current
    return cal
}()

func humanParts(_ bytes: Int64) -> (String, String) {
    let clamped = max(0, bytes)
    let b = Double(clamped)
    if b >= 1_000_000_000 { return (trimNumber(b / 1_000_000_000), "GB") }
    if b >= 1_000_000 { return (trimNumber(b / 1_000_000), "MB") }
    if b >= 1_000 { return (trimNumber(b / 1_000), "KB") }
    return ("\(clamped)", "B")
}

func human(_ bytes: Int64) -> String {
    let (n, u) = humanParts(bytes)
    return "\(n) \(u)"
}

/// 下一个重置日（洛杉矶时间）以及距离今天还有几天
func nextResetInfo(day: Int, now: Date = Date()) -> (date: Date, days: Int)? {
    guard (1...31).contains(day) else { return nil }
    let cal = laCalendar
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

/// 数据超过 15 分钟没更新时提示用户
let dataStaleInterval: TimeInterval = 15 * 60

func isDataStale(_ date: Date, now: Date = Date()) -> Bool {
    now.timeIntervalSince(date) > dataStaleInterval
}
