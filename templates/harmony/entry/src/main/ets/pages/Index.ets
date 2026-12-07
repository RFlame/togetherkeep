import { LocalTodoRepository } from '../features/todos/data/LocalTodoRepository';
import { TodoListModel } from '../features/todos/presentation/TodoListModel';
import { TodoListScreen } from '../features/todos/presentation/TodoListScreen';

@Entry
@ComponentV2
struct Index {
  @Local model: TodoListModel | undefined = undefined;
  @Local error: string = '';

  aboutToAppear(): void {
    try {
      const context = this.getUIContext().getHostContext();
      if (context === undefined) {
        throw new Error('Missing ability context');
      }
      this.model = new TodoListModel(new LocalTodoRepository(context));
    } catch (error) {
      this.error = 'Could not open local storage.';
    }
  }

  build() {
    Column() {
      if (this.model !== undefined) {
        TodoListScreen({ model: this.model })
      } else {
        Text(this.error)
      }
    }
    .width('100%')
  }
}
