import Foundation

extension Todo {
    /// Cards preview at most this many items; 「查看全部」 appears beyond it.
    static let previewLimit = 3

    var isComplete: Bool { !items.isEmpty && items.allSatisfy(\.done) }

    var displayItems: [TodoItem] { items.withCompletedLast(where: \.done) }

    var previewItems: ArraySlice<TodoItem> { displayItems.prefix(Self.previewLimit) }
}

extension Array where Element == CheckRecord {
    /// The service returns records in append order; the UI shows the newest first.
    var newestFirst: [CheckRecord] { reversed() }
}

enum RecordTime {
    /// 记录时间按本机时区显示：今天显示「今天 HH:mm」，同年「MM-DD HH:mm」，跨年带年份。
    static func label(milliseconds: Int64, now: Date = Date(), timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let date = Date(timeIntervalSince1970: Double(milliseconds) / 1_000)
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let today = calendar.dateComponents([.year, .month, .day], from: now)
        let clock = String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
        let day = String(format: "%02d-%02d", parts.month ?? 0, parts.day ?? 0)
        if parts.year == today.year, parts.month == today.month, parts.day == today.day { return "今天 " + clock }
        if parts.year == today.year { return day + " " + clock }
        return "\(parts.year ?? 0)-" + day + " " + clock
    }
}

extension Array {
    func withCompletedLast(where isComplete: (Element) -> Bool) -> [Element] {
        var incomplete: [Element] = []
        var complete: [Element] = []
        for element in self {
            if isComplete(element) {
                complete.append(element)
            } else {
                incomplete.append(element)
            }
        }
        return incomplete + complete
    }
}
