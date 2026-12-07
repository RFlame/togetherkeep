import util from "@ohos:util";
import { ServiceError } from "@normalized:N&&&entry/src/main/ets/features/todos/domain/TodoRepository&";
import type { Acquired, Created, Draft, Invitation, Item, Todo, TodoRepository } from "@normalized:N&&&entry/src/main/ets/features/todos/domain/TodoRepository&";
@ObservedV2
export class TodoListModel {
    @Trace
    page: string = 'auth';
    @Trace
    todos: Todo[] = [];
    @Trace
    selected: string = '';
    @Trace
    filter: string = '全部';
    @Trace
    cards: boolean = true;
    @Trace
    endpoint: string = '';
    @Trace
    username: string = '';
    @Trace
    online: boolean = false;
    @Trace
    busy: boolean = false;
    @Trace
    error: string = '';
    @Trace
    draft: Draft | undefined = undefined;
    @Trace
    editingText: string = '';
    @Trace
    conflict: string = '';
    @Trace
    readId: string = '';
    @Trace
    code: string = '';
    private readonly repo: TodoRepository;
    private timer: number = -1;
    private refreshing: boolean = false;
    private reviewedVersion: number = 0;
    private renewalAt: number = 0;
    private revision: number = 0;
    private cacheJSON: string = '';
    constructor(repository: TodoRepository) {
        this.repo = repository;
        this.endpoint = repository.endpoint;
        this.cards = repository.viewMode() !== 'list';
        if (repository.session)
            this.enterSession();
    }
    private enterSession(): void {
        this.username = this.repo.session!.user.name;
        this.todos = this.repo.loadCache();
        this.cacheJSON = JSON.stringify(this.todos);
        this.page = 'board';
        this.selected = '';
        this.online = false;
        this.draft = undefined;
        this.conflict = '';
    }
    private path(id: string, action: string): string { return '/todos/' + encodeURIComponent(id) + '/' + action; }
    current(): Todo | undefined { return this.todos.find((t: Todo) => t.id === this.selected); }
    owner(t: Todo): boolean { return t.ownerId === this.repo.session?.user.id; }
    blocked(t: Todo): boolean { return t.lock !== null && !t.lock.mine; }
    rows(): Todo[] {
        return this.todos.filter((t: Todo) => this.filter === '全部' || (this.filter === '个人' ? t.members.length === 1 : t.members.length > 1));
    }
    progress(t: Todo): string { return t.items.length ? t.items.filter((i: Item) => i.done).length + '/' + t.items.length : '暂无事项'; }
    selectMode(cards: boolean): void {
        this.cards = cards;
        try {
            this.repo.setViewMode(cards ? 'cards' : 'list');
        }
        catch (e) {
            this.report(e as Error);
        }
    }
    navigate(page: string): void {
        if (this.busy)
            return;
        this.page = page;
        this.error = '';
        this.code = '';
    }
    open(id: string): void {
        if (this.busy)
            return;
        this.selected = id;
        this.page = 'detail';
        this.error = '';
        this.draft = undefined;
        try {
            this.draft = this.repo.draft(id);
        }
        catch (e) {
            this.report(e as Error);
        }
    }
    foreground(value: boolean): void {
        if (this.timer >= 0)
            clearInterval(this.timer);
        this.timer = -1;
        if (value) {
            this.tick();
            this.timer = setInterval(() => this.tick(), 2000);
        }
    }
    private report(e: Error): void {
        if (e instanceof ServiceError) {
            this.error = e.message;
            if (e.status === 401 && this.repo.session)
                this.clearSession();
        }
        else {
            this.error = e.message || '连接失败，请检查服务地址和网络';
        }
    }
    private clearSession(): void {
        this.revision++;
        this.repo.forgetSession();
        this.page = 'auth';
        this.todos = [];
        this.draft = undefined;
        this.selected = '';
        this.editingText = '';
        this.conflict = '';
        this.online = false;
    }
    private async run(work: () => Promise<void>): Promise<void> {
        if (this.busy)
            return;
        this.busy = true;
        this.revision++;
        this.error = '';
        try {
            await work();
        }
        catch (e) {
            this.report(e as Error);
        }
        finally {
            this.busy = false;
        }
    }
    private async refresh(): Promise<void> {
        if (!this.repo.session)
            return;
        const revision = ++this.revision;
        try {
            const snapshot = await this.repo.getState();
            if (revision !== this.revision)
                return;
            this.online = true;
            const next = JSON.stringify(snapshot.todos);
            if (next !== this.cacheJSON) {
                this.todos = snapshot.todos;
                try {
                    this.repo.storeCache(snapshot.todos);
                    this.cacheJSON = next;
                }
                catch (e) {
                    this.report(e as Error);
                }
            }
            if (this.selected && !this.current()) {
                this.selected = '';
                this.draft = undefined;
                this.editingText = '';
                this.conflict = '';
                this.page = 'board';
                this.error = '此 Todo 的成员权限已变更';
            }
        }
        catch (e) {
            if (revision !== this.revision)
                return;
            this.online = false;
            if ((e as ServiceError).status === 401)
                this.report(e as Error);
        }
    }
    private async tick(): Promise<void> {
        if (this.busy || this.refreshing || !this.repo.session)
            return;
        this.refreshing = true;
        try {
            const d = this.draft;
            if (this.page === 'editor' && d && d.lease && !d.pending && Date.now() >= this.renewalAt) {
                const revision = this.revision;
                try {
                    await this.repo.post<Object>(this.path(d.todoId, 'renew'), { lease: d.lease });
                    this.renewalAt = Date.now() + 20000;
                }
                catch (e) {
                    if (this.revision === revision && this.draft === d && (e as ServiceError).status >= 400) {
                        d.lease = '';
                        this.repo.storeDraft(d);
                        this.error = '编辑锁已失效。草稿已保留，保存时将重新核对版本。';
                    }
                }
            }
            if (!this.busy)
                await this.refresh();
        }
        catch (e) {
            this.report(e as Error);
        }
        finally {
            this.refreshing = false;
        }
    }
    async auth(register: boolean, name: string, password: string, endpoint: string): Promise<void> {
        await this.run(async () => {
            if (!name.trim() || !password)
                throw new Error('请输入用户名和密码');
            this.repo.setEndpoint(endpoint);
            await this.repo.authenticate(register, name.trim(), password);
            this.endpoint = this.repo.endpoint;
            this.enterSession();
            await this.refresh();
        });
    }
    async logout(): Promise<void> {
        await this.run(async () => {
            try {
                await this.repo.post<Object>('/logout', {});
            }
            finally {
                this.clearSession();
            }
        });
    }
    async createOrJoin(input: string, join: boolean): Promise<void> {
        await this.run(async () => {
            const value = input.trim();
            if (!value)
                throw new Error(join ? '请输入邀请码' : '请输入 Todo 标题');
            const result = join ? await this.repo.post<Created>('/join', { code: value }) :
                await this.repo.post<Created>('/todos', { title: value });
            await this.refresh();
            const todo = this.todos.find((t: Todo) => t.id === result.id);
            this.filter = '全部';
            this.selected = todo ? todo.id : '';
            this.draft = todo ? this.repo.draft(todo.id) : undefined;
            this.page = todo ? 'detail' : 'board';
        });
    }
    async invite(): Promise<void> {
        await this.run(async () => { this.code = (await this.repo.post<Invitation>(this.path(this.selected, 'invite'), {})).code; });
    }
    async removeMember(id: string): Promise<void> {
        await this.run(async () => {
            await this.repo.post<Object>(this.path(this.selected, 'remove-member'), { userId: id });
            await this.refresh();
        });
    }
    async check(todo: Todo, item: Item): Promise<void> {
        if (this.blocked(todo))
            return;
        await this.run(async () => {
            try {
                await this.repo.post<Object>(this.path(todo.id, 'check'), { itemId: item.id, done: !item.done });
            }
            finally {
                await this.refresh();
            }
        });
    }
    private applyAcquired(todo: Todo): void {
        this.todos = this.todos.map((current: Todo) => current.id === todo.id ? todo : current);
        this.cacheJSON = '';
        this.renewalAt = Date.now() + 20000;
    }
    private writeDraft(d: Draft): void {
        this.repo.storeDraft(d);
        this.draft = d;
    }
    private enterDraft(d: Draft): void {
        this.writeDraft(d);
        this.editingText = d.text;
        this.conflict = '';
        this.page = 'editor';
    }
    async start(item?: Item): Promise<void> {
        await this.run(async () => {
            const t = this.current();
            if (!t)
                return;
            if (item && this.blocked(t)) {
                this.readId = item.id;
                this.page = 'read';
                return;
            }
            if (this.draft)
                throw new Error('请先继续或舍弃下方的本机草稿');
            let lease = '';
            if (item) {
                const requestedId = item.id;
                let result: Acquired;
                try {
                    result = await this.repo.post<Acquired>(this.path(t.id, 'lock'), {});
                }
                catch (e) {
                    if ((e as ServiceError).status === 423) {
                        await this.refresh();
                        if (this.current()) {
                            this.readId = requestedId;
                            this.page = 'read';
                        }
                    }
                    throw e as Error;
                }
                this.applyAcquired(result.todo);
                lease = result.lease;
                item = result.todo.items.find((i: Item) => i.id === requestedId);
                if (!item) {
                    await this.repo.post<Object>(this.path(t.id, 'unlock'), { lease: lease });
                    throw new Error('事项已变更，请重试');
                }
            }
            this.enterDraft({ todoId: t.id, itemId: item ? item.id : '', text: item ? item.text : '',
                version: item ? item.version : 0, lease: lease, requestId: util.generateRandomUUID(), pending: false });
        });
    }
    resume(): void {
        if (this.draft && !this.busy)
            this.enterDraft(this.draft);
    }
    changeText(value: string): void {
        const d = this.draft;
        if (!d || this.busy || d.pending)
            return;
        this.editingText = value;
        d.text = value;
        try {
            this.repo.storeDraft(d);
        }
        catch (error) {
            this.report(error as Error);
        }
    }
    private async unlock(d: Draft): Promise<void> {
        if (!d.lease)
            return;
        try {
            await this.repo.post<Object>(this.path(d.todoId, 'unlock'), { lease: d.lease });
        }
        catch (_) { /* The server expires unreachable leases after 60 seconds. */ }
        d.lease = '';
    }
    async leaveDraft(discard: boolean): Promise<void> {
        await this.run(async () => {
            const d = this.draft;
            if (!d)
                return;
            // A pending request may have committed. Preserve its exact payload for replay.
            if (!d.pending || discard)
                await this.unlock(d);
            if (discard) {
                this.repo.discardDraft(d.todoId);
                this.draft = undefined;
            }
            else
                this.writeDraft(d);
            this.page = 'detail';
            this.conflict = '';
            await this.refresh();
        });
    }
    private async acquireForSave(d: Draft): Promise<boolean> {
        const acquired = await this.repo.post<Acquired>(this.path(d.todoId, 'lock'), {});
        this.applyAcquired(acquired.todo);
        d.lease = acquired.lease;
        this.writeDraft(d);
        const latest = acquired.todo.items.find((i: Item) => i.id === d.itemId);
        if (!latest)
            throw new Error('找不到原事项，草稿已保留');
        if (latest.version !== d.version) {
            this.reviewedVersion = latest.version;
            this.conflict = latest.text;
            this.error = '原事项已更新，请对照最新内容调整草稿，再确认合并';
            return false;
        }
        return true;
    }
    confirmMerge(): void {
        if (this.draft && this.conflict && !this.busy) {
            this.draft.version = this.reviewedVersion;
            this.draft.requestId = util.generateRandomUUID();
            this.writeDraft(this.draft);
            this.conflict = '';
            this.error = '';
            this.save();
        }
    }
    async save(): Promise<void> {
        await this.run(async () => {
            const d = this.draft;
            if (!d || !d.text.trim() || this.conflict)
                return;
            if (d.itemId && !d.lease && !d.pending && !(await this.acquireForSave(d)))
                return;
            d.pending = true;
            this.writeDraft(d);
            try {
                if (d.itemId)
                    await this.repo.post<Object>(this.path(d.todoId, 'edit'), {
                        itemId: d.itemId, text: d.text, lease: d.lease, version: d.version, requestId: d.requestId
                    });
                else
                    await this.repo.post<Created>(this.path(d.todoId, 'items'), { text: d.text, requestId: d.requestId });
            }
            catch (e) {
                if (e instanceof ServiceError && e.status < 500) {
                    d.pending = false;
                    if (d.itemId && (e.status === 409 || e.status === 423)) {
                        await this.unlock(d);
                        this.writeDraft(d);
                        if (!(await this.acquireForSave(d)))
                            return;
                        this.error = '已重新取得编辑锁，请确认内容后再保存';
                        return;
                    }
                    this.writeDraft(d);
                }
                else {
                    this.error = '尚未收到保存结果。草稿已保留，请点「完成」重试。';
                    return;
                }
                throw e as Error;
            }
            this.repo.discardDraft(d.todoId);
            this.draft = undefined;
            this.editingText = '';
            this.page = 'detail';
            this.error = '';
            await this.refresh();
        });
    }
    back(): boolean {
        if (this.busy)
            return true;
        if (this.page === 'editor') {
            this.leaveDraft(false);
            return true;
        }
        if (this.page === 'read' || this.page === 'members') {
            this.navigate('detail');
            return true;
        }
        if (this.page === 'auth' || this.page === 'board')
            return false;
        this.navigate('board');
        return true;
    }
}
