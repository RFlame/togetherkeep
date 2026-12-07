package __APP_ID__.features.todos.domain

import kotlinx.coroutines.flow.Flow

data class TodoItem(val id: String, val title: String, val completed: Boolean)

interface TodoRepository {
    fun observe(): Flow<TodoItem>
    suspend fun setCompletion(id: String, completed: Boolean)
}
