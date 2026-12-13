import Foundation

@main
struct StateContractTests {
    static func main() throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
        let decoder = JSONDecoder()
        let state = try decoder.decode(BoardState.self, from: data)
        precondition(state.todos.count == 1)
        let todo = state.todos[0]
        precondition(todo.ownerId == state.user.id)
        precondition(todo.lock == nil)
        precondition(todo.createdAt == 1_764_547_200_125)
        precondition(todo.items.count == 1)
        precondition(todo.items[0].createdAt == 1_764_547_202_500)
        precondition(todo.items[0].text.contains("\n") && todo.items[0].done)
        precondition(todo.items[0].recordCount == 1)
        let record = try XCTUnwrap(todo.items[0].lastRecord)
        precondition(record.actorId == state.user.id && record.actorName == "陈晨")
        precondition(record.action == "check" && record.at == 1_764_547_202_500)

        for timestamp in [nil, NSNull()] {
            var payload = try JSONSerialization.jsonObject(with: data) as! [String: Any]
            var todos = payload["todos"] as! [[String: Any]]
            var items = todos[0]["items"] as! [[String: Any]]
            todos[0]["createdAt"] = timestamp
            items[0]["createdAt"] = timestamp
            // A service or a cached snapshot from before operation records has neither field.
            items[0].removeValue(forKey: "lastRecord")
            items[0].removeValue(forKey: "recordCount")
            todos[0]["items"] = items
            payload["todos"] = todos
            payload["futureField"] = true
            let legacy = try decoder.decode(BoardState.self, from: JSONSerialization.data(withJSONObject: payload))
            precondition(legacy.todos[0].createdAt == nil)
            precondition(legacy.todos[0].items[0].createdAt == nil)
            precondition(legacy.todos[0].items[0].lastRecord == nil)
            precondition(legacy.todos[0].items[0].recordCount == 0)
        }

        print("Shared state response tests passed")
    }
}

private func XCTUnwrap<T>(_ value: T?) throws -> T {
    guard let value else { throw ContractError.missingValue }
    return value
}

private enum ContractError: Error { case missingValue }
