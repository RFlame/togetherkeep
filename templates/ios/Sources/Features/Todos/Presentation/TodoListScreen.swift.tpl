import SwiftUI

struct TodoListScreen: View {
    @State var model: TodoListModel

    var body: some View {
        NavigationStack {
            List {
                Toggle(model.item.title, isOn: Binding(
                    get: { model.item.completed },
                    set: { model.setCompleted($0) }
                ))
            }
            .navigationTitle("Tasks")
        }
    }
}
