import SwiftUI

@main
struct TogetherApp: App {
    var body: some Scene {
        WindowGroup {
            TodoListScreen(model: TodoListModel(repository: LocalTodoRepository()))
        }
    }
}
