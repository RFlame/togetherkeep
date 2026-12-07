import { TodoListModel } from './TodoListModel';
@ComponentV2
export struct TodoListScreen {
  @Require @Param model: TodoListModel;

  build() {
    Column({ space: 12 }) {
      Text('Tasks').fontSize(24).fontWeight(FontWeight.Bold)
      Row() {
        Checkbox({ name: this.model.item.id, group: 'todos' })
          .select(this.model.item.completed)
          .enabled(!this.model.saving)
          .onChange((value: boolean) => {
            this.model.setCompleted(value);
          })
        Text(this.model.item.title)
      }
      if (this.model.error.length > 0) {
        Text(this.model.error)
      }
    }
    .padding(20)
    .alignItems(HorizontalAlign.Start)
    .width('100%')
  }
}
