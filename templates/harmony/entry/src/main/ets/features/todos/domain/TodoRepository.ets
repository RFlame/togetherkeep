export interface TodoItem {
  id: string;
  title: string;
  completed: boolean;
}

export interface TodoRepository {
  load(): TodoItem;
  setCompletion(id: string, completed: boolean): Promise<void>;
}
