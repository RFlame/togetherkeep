struct TodoItem {
    let id: String
    let title: String
    var completed: Bool
}

@MainActor
protocol TodoRepository {
    func load() -> TodoItem
    func setCompletion(id: String, completed: Bool)
}
