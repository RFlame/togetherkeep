import { TodoItem, TodoRepository } from '../domain/TodoRepository';

@ObservedV2
export class TodoListModel {
  @Trace item: TodoItem;
  @Trace saving: boolean = false;
  @Trace error: string = '';
  private readonly repository: TodoRepository;

  constructor(repository: TodoRepository) {
    this.repository = repository;
    this.item = repository.load();
  }

  async setCompleted(completed: boolean): Promise<void> {
    if (this.saving) {
      return;
    }
    this.saving = true;
    this.error = '';
    try {
      await this.repository.setCompletion(this.item.id, completed);
      this.item = this.repository.load();
    } catch (error) {
      this.error = 'Could not save the task. Try again.';
    } finally {
      this.saving = false;
    }
  }
}
