package __APP_ID__.features.todos.data

import android.content.Context
import __APP_ID__.features.todos.domain.TodoItem
import __APP_ID__.features.todos.domain.TodoRepository
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.withContext

class LocalTodoRepository(context: Context) : TodoRepository {
    private val storage = context.getSharedPreferences("todos", Context.MODE_PRIVATE)
    private val item = MutableStateFlow(
        TodoItem("welcome", "Try completing this task", storage.getBoolean("welcome", false)),
    )

    override fun observe() = item.asStateFlow()

    override suspend fun setCompletion(id: String, completed: Boolean) {
        withContext(Dispatchers.IO) {
            require(id == item.value.id)
            check(storage.edit().putBoolean(id, completed).commit())
            item.value = item.value.copy(completed = completed)
        }
    }
}
