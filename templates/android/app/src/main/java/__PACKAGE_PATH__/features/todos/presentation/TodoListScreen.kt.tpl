package __APP_ID__.features.todos.presentation

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Checkbox
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle

@Composable
fun TodoListScreen(model: TodoListViewModel, modifier: Modifier = Modifier) {
    val item by model.item.collectAsStateWithLifecycle()
    val saving by model.saving.collectAsStateWithLifecycle()
    val error by model.error.collectAsStateWithLifecycle()

    Column(modifier.padding(16.dp)) {
        item?.let { todo ->
            Row(verticalAlignment = Alignment.CenterVertically) {
                Checkbox(todo.completed, { model.setCompleted(todo.id, it) }, enabled = !saving)
                Text(todo.title)
            }
        }
        if (error) Text("Could not save the task. Try again.")
    }
}
