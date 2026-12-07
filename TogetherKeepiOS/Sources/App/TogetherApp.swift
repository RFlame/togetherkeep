import SwiftUI

@main
struct TogetherApp: App {
    @State private var model = TodoListModel(repository: ServiceTodoRepository())

    var body: some Scene {
        WindowGroup { TodoListScreen(model: model) }
    }
}
