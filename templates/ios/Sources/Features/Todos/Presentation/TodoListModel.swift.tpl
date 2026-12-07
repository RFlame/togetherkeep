import Observation

@MainActor
@Observable
final class TodoListModel {
    private let repository: any TodoRepository
    private(set) var item: TodoItem

    init(repository: any TodoRepository) {
        self.repository = repository
        self.item = repository.load()
    }

    func setCompleted(_ completed: Bool) {
        repository.setCompletion(id: item.id, completed: completed)
        item = repository.load()
    }
}
