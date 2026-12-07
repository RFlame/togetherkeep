import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { TodoItem, TodoRepository } from '../domain/TodoRepository';

export class LocalTodoRepository implements TodoRepository {
  private readonly storage: preferences.Preferences;
  private readonly taskID: string = 'welcome';

  constructor(context: common.Context) {
    this.storage = preferences.getPreferencesSync(context, { name: 'todos' });
  }

  load(): TodoItem {
    return {
      id: this.taskID,
      title: 'Try completing this task',
      completed: this.storage.getSync(this.taskID, false) === true,
    };
  }

  async setCompletion(id: string, completed: boolean): Promise<void> {
    if (id !== this.taskID) {
      return;
    }
    await this.storage.put(id, completed);
    await this.storage.flush();
  }
}
