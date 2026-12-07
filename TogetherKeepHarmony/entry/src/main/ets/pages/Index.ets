import { LocalTodoRepository } from '../features/todos/data/LocalTodoRepository'
import { TodoListModel } from '../features/todos/presentation/TodoListModel'
import { TodoListScreen } from '../features/todos/presentation/TodoListScreen'

@Entry
@ComponentV2
struct Index {
  @Local model: TodoListModel | undefined = undefined
  @Local error: string = ''

  aboutToAppear(): void {
    try {
      const context = this.getUIContext().getHostContext()
      if (!context) throw new Error('应用上下文暂不可用')
      this.model = new TodoListModel(new LocalTodoRepository(context))
      this.model.foreground(true)
    } catch (e) { this.error = '打开本机数据失败。' + (e as Error).message }
  }
  onPageShow(): void { this.model?.foreground(true) }
  onPageHide(): void { this.model?.foreground(false) }
  aboutToDisappear(): void { this.model?.foreground(false) }
  onBackPress(): boolean { return this.model?.back() ?? false }

  build() {
    Column() {
      if (this.model !== undefined) { TodoListScreen({ model: this.model }) }
      else { Text(this.error).padding(16) }
    }.width('100%').height('100%')
  }
}
