package __APP_ID__.features.todos.presentation

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import __APP_ID__.features.todos.domain.TodoRepository
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

class TodoListViewModel(private val repository: TodoRepository) : ViewModel() {
    val item = repository.observe().stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), null)
    private val savingState = MutableStateFlow(false)
    private val errorState = MutableStateFlow(false)
    val saving = savingState.asStateFlow()
    val error = errorState.asStateFlow()

    fun setCompleted(id: String, completed: Boolean) {
        if (savingState.value) return
        savingState.value = true
        errorState.value = false
        viewModelScope.launch {
            try {
                repository.setCompletion(id, completed)
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (failure: Exception) {
                errorState.value = true
            } finally {
                savingState.value = false
            }
        }
    }
}
