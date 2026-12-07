import Foundation

struct LocalTodoRepository: TodoRepository {
    private let defaults: UserDefaults
    private let taskID = "welcome"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> TodoItem {
        TodoItem(id: taskID, title: "Try completing this task",
                 completed: defaults.bool(forKey: taskID))
    }

    func setCompletion(id: String, completed: Bool) {
        guard id == taskID else { return }
        defaults.set(completed, forKey: id)
    }
}
