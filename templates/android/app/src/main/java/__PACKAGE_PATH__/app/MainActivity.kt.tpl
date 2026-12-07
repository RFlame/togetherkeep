package __APP_ID__.app

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.ui.Modifier
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import __APP_ID__.features.todos.data.LocalTodoRepository
import __APP_ID__.features.todos.presentation.TodoListScreen
import __APP_ID__.features.todos.presentation.TodoListViewModel

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val factory = viewModelFactory {
            initializer { TodoListViewModel(LocalTodoRepository(applicationContext)) }
        }
        val model = ViewModelProvider(this, factory)[TodoListViewModel::class.java]
        setContent {
            MaterialTheme {
                Scaffold { insets -> TodoListScreen(model, Modifier.padding(insets)) }
            }
        }
    }
}
