extension Todo {
    /// Cards preview at most this many items; 「查看全部」 appears beyond it.
    static let previewLimit = 5

    var isComplete: Bool { !items.isEmpty && items.allSatisfy(\.done) }

    var displayItems: [TodoItem] { items.withCompletedLast(where: \.done) }

    var previewItems: ArraySlice<TodoItem> { displayItems.prefix(Self.previewLimit) }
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
