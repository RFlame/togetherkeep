export interface User {
    id: string;
    name: string;
}
export interface Item {
    id: string;
    text: string;
    done: boolean;
    version: number;
}
export interface Lock {
    userId: string;
    name: string;
    mine: boolean;
}
export interface Todo {
    id: string;
    title: string;
    ownerId: string;
    members: User[];
    items: Item[];
    lock: Lock | null;
}
export interface Snapshot {
    user: User;
    todos: Todo[];
}
export interface Session {
    endpoint: string;
    token: string;
    user: User;
}
export interface LoginResult {
    token: string;
    user: User;
}
export interface Acquired {
    lease: string;
    todo: Todo;
}
export interface Created {
    id: string;
}
export interface Invitation {
    code: string;
}
export interface ErrorReply {
    error: string;
}
export interface Draft {
    todoId: string;
    itemId: string;
    text: string;
    version: number;
    lease: string;
    requestId: string;
    pending: boolean;
}
export interface Payload {
    username?: string;
    password?: string;
    title?: string;
    text?: string;
    code?: string;
    userId?: string;
    itemId?: string;
    done?: boolean;
    requestId?: string;
    version?: number;
    lease?: string;
}
export class ServiceError extends Error {
    status: number;
    constructor(status: number, message: string) {
        super(message);
        this.status = status;
    }
}
export interface TodoRepository {
    endpoint: string;
    session: Session | undefined;
    setEndpoint(address: string): void;
    authenticate(register: boolean, name: string, password: string): Promise<void>;
    forgetSession(): void;
    getState(): Promise<Snapshot>;
    post<T>(path: string, body: Payload): Promise<T>;
    loadCache(): Todo[];
    storeCache(todos: Todo[]): void;
    draft(todoId: string): Draft | undefined;
    storeDraft(draft: Draft): void;
    discardDraft(todoId: string): void;
    viewMode(): string;
    setViewMode(value: string): void;
}
