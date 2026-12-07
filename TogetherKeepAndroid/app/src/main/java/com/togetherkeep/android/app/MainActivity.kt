package com.togetherkeep.android.app

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.togetherkeep.android.features.todos.data.AndroidTodoRepository
import com.togetherkeep.android.features.todos.presentation.TodoListScreen
import com.togetherkeep.android.features.todos.presentation.TodoListViewModel

class MainActivity : ComponentActivity() {
    private lateinit var model: TodoListViewModel
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val factory = viewModelFactory { initializer { TodoListViewModel(AndroidTodoRepository(applicationContext)) } }
        model = ViewModelProvider(this, factory)[TodoListViewModel::class.java]
        setContent { TodoListScreen(model) }
    }
    override fun onStart() { super.onStart(); model.foreground() }
    override fun onStop() { model.background(); super.onStop() }
}
