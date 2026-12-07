if (!("finalizeConstruction" in ViewPU.prototype)) {
    Reflect.set(ViewPU.prototype, "finalizeConstruction", () => { });
}
import type { Item, Todo, User } from '../domain/TodoRepository';
import type { TodoListModel } from './TodoListModel';
export class TodoListScreen extends ViewV2 {
    constructor(parent, params, __localStorage, elmtId = -1, paramsLambda, extraInfo) {
        super(parent, elmtId, extraInfo);
        this.initParam("model", (params && "model" in params) ? params.model : undefined);
        this.name = '';
        this.password = '';
        this.address = '';
        this.register = false;
        this.input = '';
        this.finalizeConstruction();
    }
    public resetStateVarsOnReuse(params: Object): void {
        this.resetParam("model", (params && "model" in params) ? params.model : undefined);
        this.name = '';
        this.password = '';
        this.address = '';
        this.register = false;
        this.input = '';
    }
    @Param
    readonly model: TodoListModel;
    @Local
    name: string;
    @Local
    password: string;
    @Local
    address: string;
    @Local
    register: boolean;
    @Local
    input: string;
    aboutToAppear(): void { this.address = this.model.endpoint; }
    action(label: string, click: () => void, primary: boolean = false, enabled: boolean = true, parent = null) {
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            Button.createWithLabel(label, { type: ButtonType.Capsule });
            Button.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(17:5)", "entry");
            Button.fontColor(primary ? { "id": 16777229, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" } : { "id": 16777219, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" });
            Button.backgroundColor(primary ? { "id": 16777220, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" } : { "id": 16777230, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" });
            Button.fontSize(14);
            Button.fontWeight(FontWeight.Medium);
            Button.height(40);
            Button.constraintSize({ minWidth: 44 });
            Button.padding({ left: 12, right: 12 });
            Button.enabled(enabled && !this.model.busy);
            Button.onClick(click);
        }, Button);
        Button.pop();
    }
    heading(value: string, parent = null) {
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            Text.create(value);
            Text.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(27:5)", "entry");
            Text.fontSize(31);
            Text.fontWeight(FontWeight.Bold);
            Text.fontColor({ "id": 16777223, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" });
            Text.width('100%');
            Text.maxLines(3);
            Text.textOverflow({ overflow: TextOverflow.Ellipsis });
        }, Text);
        Text.pop();
    }
    small(value: string, parent = null) {
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            Text.create(value);
            Text.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(33:5)", "entry");
            Text.fontSize(13);
            Text.fontColor({ "id": 16777227, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" });
        }, Text);
        Text.pop();
    }
    notice(value: string, parent = null) {
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            Text.create(value);
            Text.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(38:5)", "entry");
            Text.fontSize(14);
            Text.fontColor({ "id": 16777219, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" });
            Text.width('100%');
            Text.padding(12);
            Text.backgroundColor({ "id": 16777230, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" });
            Text.borderRadius(12);
        }, Text);
        Text.pop();
    }
    backbar(title: string, parent = null) {
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            Row.create({ space: 12 });
            Row.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(44:5)", "entry");
            Row.width('100%');
        }, Row);
        this.action.bind(this)('‹ 返回', () => { this.model.back(); });
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            Text.create(title);
            Text.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(46:7)", "entry");
            Text.fontSize(17);
            Text.fontWeight(FontWeight.Medium);
            Text.fontColor({ "id": 16777223, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" });
        }, Text);
        Text.pop();
        Row.pop();
    }
    auth(parent = null) {
        this.heading.bind(this)(this.register ? '创建账号' : '登录一起记');
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            TextInput.create({ text: this.address, placeholder: '服务地址，如 http://192.168.1.2:8787' });
            TextInput.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(53:5)", "entry");
            TextInput.accessibilityText('服务地址');
            TextInput.onChange((v: string) => { this.address = v; });
        }, TextInput);
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            TextInput.create({ text: this.name, placeholder: '用户名' });
            TextInput.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(55:5)", "entry");
            TextInput.maxLength(40);
            TextInput.onChange((v: string) => { this.name = v; });
        }, TextInput);
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            TextInput.create({ text: this.password, placeholder: '密码（至少 6 位）' });
            TextInput.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(57:5)", "entry");
            TextInput.type(InputType.Password);
            TextInput.maxLength(128);
            TextInput.onChange((v: string) => { this.password = v; });
        }, TextInput);
        this.action.bind(this)(this.register ? '注册并登录' : '登录', () => {
            this.model.auth(this.register, this.name, this.password, this.address).then(() => {
                if (this.model.page !== 'auth')
                    this.password = '';
            });
        }, true, !!this.name.trim() && this.password.length >= 6);
        this.action.bind(this)(this.register ? '已有账号，去登录' : '创建新账号', () => {
            this.model.error = '';
            this.register = !this.register;
        });
    }
    check(todo: Todo, record: Item, preview: boolean, parent = null) {
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            Row.create({ space: 7 });
            Row.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(72:5)", "entry");
            Row.width(preview ? '100%' : 44);
            Row.constraintSize({ minHeight: 44 });
            Row.justifyContent(preview ? FlexAlign.Start : FlexAlign.Center);
            Row.opacity(this.model.blocked(todo) ? 0.6 : 1);
            Row.enabled(!this.model.blocked(todo) && this.model.online && !this.model.busy);
            Row.accessibilityText((record.done ? '取消完成 ' : '完成 ') + record.text.split('\n')[0]);
            Row.onClick(() => { this.model.check(todo, record); });
        }, Row);
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            Text.create(record.done ? '✓' : '');
            Text.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(73:7)", "entry");
            Text.width(20);
            Text.height(20);
            Text.borderRadius(10);
            Text.border({ width: 1, color: record.done ? { "id": 16777221, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" } : { "id": 16777227, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" } });
            Text.backgroundColor(record.done ? { "id": 16777222, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" } : Color.Transparent);
            Text.fontSize(14);
            Text.fontColor({ "id": 16777221, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" });
            Text.textAlign(TextAlign.Center);
        }, Text);
        Text.pop();
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            If.create();
            if (preview) {
                this.ifElseBranchUpdateFunction(0, () => {
                    this.observeComponentCreation2((elmtId, isInitialRender) => {
                        Text.create(record.text.split('\n')[0]);
                        Text.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(78:9)", "entry");
                        Text.layoutWeight(1);
                        Text.maxLines(2);
                        Text.textOverflow({ overflow: TextOverflow.Ellipsis });
                        Text.fontSize(14);
                        Text.fontColor(record.done ? { "id": 16777227, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" } : { "id": 16777223, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" });
                        Text.decoration({ type: record.done ? TextDecorationType.LineThrough : TextDecorationType.None });
                    }, Text);
                    Text.pop();
                });
            }
            else {
                this.ifElseBranchUpdateFunction(1, () => {
                });
            }
        }, If);
        If.pop();
        Row.pop();
    }
    card(todo: Todo, parent = null) {
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            Column.create({ space: 3 });
            Column.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(91:5)", "entry");
            Column.width('49%');
            Column.padding(12);
            Column.alignItems(HorizontalAlign.Start);
            Column.backgroundColor({ "id": 16777225, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" });
            Column.borderRadius(15);
            Column.border({ width: 1, color: { "id": 16777224, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" } });
            Column.margin({ bottom: 8 });
        }, Column);
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            Column.create({ space: 4 });
            Column.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(92:7)", "entry");
            Column.width('100%');
            Column.alignItems(HorizontalAlign.Start);
            Column.padding({ bottom: 6 });
            Column.onClick(() => { this.model.open(todo.id); });
        }, Column);
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            Row.create();
            Row.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(93:9)", "entry");
            Row.width('100%');
        }, Row);
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            Text.create(todo.members.length > 1 ? '协作' : '个人');
            Text.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(94:11)", "entry");
            Text.fontSize(12);
            Text.fontColor({ "id": 16777219, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" });
        }, Text);
        Text.pop();
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            Blank.create();
            Blank.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(95:11)", "entry");
        }, Blank);
        Blank.pop();
        this.small.bind(this)(this.model.progress(todo) + ' ›');
        Row.pop();
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            Text.create(todo.title);
            Text.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(98:9)", "entry");
            Text.fontSize(18);
            Text.fontWeight(FontWeight.Bold);
            Text.fontColor({ "id": 16777223, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" });
            Text.maxLines(2);
            Text.textOverflow({ overflow: TextOverflow.Ellipsis });
        }, Text);
        Text.pop();
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            If.create();
            if (this.model.blocked(todo)) {
                this.ifElseBranchUpdateFunction(0, () => {
                    this.small.bind(this)(todo.lock!.name + '正在编辑 · 只读');
                });
            }
            else {
                this.ifElseBranchUpdateFunction(1, () => {
                });
            }
        }, If);
        If.pop();
        Column.pop();
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            ForEach.create();
            const forEachItemGenFunction = _item => {
                const record = _item;
                this.observeComponentCreation2((elmtId, isInitialRender) => {
                    Divider.create();
                    Divider.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(106:9)", "entry");
                    Divider.color({ "id": 16777224, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" });
                }, Divider);
                this.check.bind(this)(todo, record, true);
            };
            this.forEachUpdateFunction(elmtId, todo.items.slice(0, 3), forEachItemGenFunction, (record: Item) => JSON.stringify(record) + JSON.stringify(todo.lock), false, false);
        }, ForEach);
        ForEach.pop();
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            If.create();
            if (todo.items.length > 3) {
                this.ifElseBranchUpdateFunction(0, () => {
                    this.observeComponentCreation2((elmtId, isInitialRender) => {
                        Text.create('查看全部 ' + todo.items.length + ' 项 ›');
                        Text.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(110:9)", "entry");
                        Text.fontSize(13);
                        Text.fontColor({ "id": 16777219, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" });
                        Text.height(40);
                        Text.onClick(() => { this.model.open(todo.id); });
                    }, Text);
                    Text.pop();
                });
            }
            else {
                this.ifElseBranchUpdateFunction(1, () => {
                });
            }
        }, If);
        If.pop();
        Column.pop();
    }
    listRow(todo: Todo, parent = null) {
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            Row.create({ space: 12 });
            Row.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(119:5)", "entry");
            Row.padding(14);
            Row.width('100%');
            Row.backgroundColor({ "id": 16777225, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" });
            Row.borderRadius(12);
            Row.onClick(() => { this.model.open(todo.id); });
        }, Row);
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            Column.create({ space: 4 });
            Column.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(120:7)", "entry");
            Column.layoutWeight(1);
            Column.alignItems(HorizontalAlign.Start);
        }, Column);
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            Text.create(todo.title);
            Text.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(121:9)", "entry");
            Text.fontSize(18);
            Text.fontWeight(FontWeight.Medium);
            Text.fontColor({ "id": 16777223, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" });
        }, Text);
        Text.pop();
        this.small.bind(this)(todo.members.length > 1 ? '协作 · ' + todo.members.length + ' 人' : '仅自己');
        Column.pop();
        this.small.bind(this)(this.model.progress(todo) + ' ›');
        Row.pop();
    }
    board(parent = null) {
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            Row.create({ space: 5 });
            Row.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(131:5)", "entry");
            Row.width('100%');
        }, Row);
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            Text.create('Todo 面板');
            Text.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(132:7)", "entry");
            Text.fontSize(31);
            Text.fontWeight(FontWeight.Bold);
            Text.fontColor({ "id": 16777223, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" });
            Text.layoutWeight(1);
        }, Text);
        Text.pop();
        this.action.bind(this)('＋ 新建', () => { this.input = ''; this.model.navigate('create'); }, true);
        Row.pop();
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            Row.create({ space: 6 });
            Row.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(135:5)", "entry");
            Row.width('100%');
        }, Row);
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            ForEach.create();
            const forEachItemGenFunction = _item => {
                const tab = _item;
                this.observeComponentCreation2((elmtId, isInitialRender) => {
                    Button.createWithLabel(tab);
                    Button.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(137:9)", "entry");
                    Button.height(38);
                    Button.fontSize(14);
                    Button.fontColor({ "id": 16777223, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" });
                    Button.backgroundColor(this.model.filter === tab ? { "id": 16777220, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" } : { "id": 16777230, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" });
                    Button.onClick(() => { this.model.filter = tab; });
                }, Button);
                Button.pop();
            };
            this.forEachUpdateFunction(elmtId, ['全部', '个人', '协作'], forEachItemGenFunction);
        }, ForEach);
        ForEach.pop();
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            Blank.create();
            Blank.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(141:7)", "entry");
        }, Blank);
        Blank.pop();
        this.action.bind(this)(this.model.cards ? '列表视图' : '卡片视图', () => { this.model.selectMode(!this.model.cards); });
        Row.pop();
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            If.create();
            if (!this.model.rows().length) {
                this.ifElseBranchUpdateFunction(0, () => {
                    this.small.bind(this)('暂无 Todo');
                });
            }
            else if (this.model.cards) {
                this.ifElseBranchUpdateFunction(1, () => {
                    this.observeComponentCreation2((elmtId, isInitialRender) => {
                        Flex.create({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween, alignItems: ItemAlign.Start });
                        Flex.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(147:7)", "entry");
                        Flex.width('100%');
                    }, Flex);
                    this.observeComponentCreation2((elmtId, isInitialRender) => {
                        ForEach.create();
                        const forEachItemGenFunction = _item => {
                            const todo = _item;
                            this.card.bind(this)(todo);
                        };
                        this.forEachUpdateFunction(elmtId, this.model.rows(), forEachItemGenFunction, (todo: Todo) => JSON.stringify(todo), false, false);
                    }, ForEach);
                    ForEach.pop();
                    Flex.pop();
                });
            }
            else {
                this.ifElseBranchUpdateFunction(2, () => {
                    this.observeComponentCreation2((elmtId, isInitialRender) => {
                        ForEach.create();
                        const forEachItemGenFunction = _item => {
                            const todo = _item;
                            this.listRow.bind(this)(todo);
                        };
                        this.forEachUpdateFunction(elmtId, this.model.rows(), forEachItemGenFunction, (todo: Todo) => JSON.stringify(todo), false, false);
                    }, ForEach);
                    ForEach.pop();
                });
            }
        }, If);
        If.pop();
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            Row.create({ space: 8 });
            Row.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(153:5)", "entry");
            Row.width('100%');
        }, Row);
        this.action.bind(this)('加入协作', () => { this.input = ''; this.model.navigate('join'); });
        this.action.bind(this)('账号', () => { this.model.navigate('account'); });
        Row.pop();
    }
    detail(todo: Todo, parent = null) {
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            Row.create();
            Row.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(160:5)", "entry");
            Row.width('100%');
        }, Row);
        this.action.bind(this)('‹ 面板', () => { this.model.back(); });
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            Blank.create();
            Blank.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(162:7)", "entry");
        }, Blank);
        Blank.pop();
        this.action.bind(this)(todo.members.length > 1 ? '成员' : '邀请协作', () => { this.model.navigate('members'); });
        Row.pop();
        this.heading.bind(this)(todo.title);
        this.small.bind(this)(todo.items.length ? '已完成 ' + this.model.progress(todo) : '暂无事项');
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            If.create();
            if (todo.lock) {
                this.ifElseBranchUpdateFunction(0, () => {
                    this.notice.bind(this)(todo.lock.mine ? '你正在编辑 · 此 Todo 已锁定' : todo.lock.name + '正在编辑 · 此 Todo 当前只读');
                });
            }
            else {
                this.ifElseBranchUpdateFunction(1, () => {
                });
            }
        }, If);
        If.pop();
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            If.create();
            if (this.model.draft) {
                this.ifElseBranchUpdateFunction(0, () => {
                    this.action.bind(this)('继续本机草稿', () => { this.model.resume(); });
                });
            }
            else {
                this.ifElseBranchUpdateFunction(1, () => {
                });
            }
        }, If);
        If.pop();
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            ForEach.create();
            const forEachItemGenFunction = _item => {
                const record = _item;
                this.observeComponentCreation2((elmtId, isInitialRender) => {
                    Row.create({ space: 8 });
                    Row.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(174:7)", "entry");
                    Row.width('100%');
                    Row.constraintSize({ minHeight: 48 });
                }, Row);
                this.check.bind(this)(todo, record, false);
                this.observeComponentCreation2((elmtId, isInitialRender) => {
                    Column.create({ space: 4 });
                    Column.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(176:9)", "entry");
                    Column.layoutWeight(1);
                    Column.alignItems(HorizontalAlign.Start);
                    Column.onClick(() => { this.model.start(record); });
                }, Column);
                this.observeComponentCreation2((elmtId, isInitialRender) => {
                    Text.create(record.text.split('\n')[0]);
                    Text.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(177:11)", "entry");
                    Text.fontSize(17);
                    Text.fontWeight(FontWeight.Medium);
                    Text.fontColor(record.done ? { "id": 16777227, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" } : { "id": 16777223, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" });
                    Text.decoration({ type: record.done ? TextDecorationType.LineThrough : TextDecorationType.None });
                }, Text);
                Text.pop();
                this.observeComponentCreation2((elmtId, isInitialRender) => {
                    If.create();
                    if (record.text.includes('\n')) {
                        this.ifElseBranchUpdateFunction(0, () => {
                            this.small.bind(this)(record.text.split('\n')[1]);
                        });
                    }
                    else {
                        this.ifElseBranchUpdateFunction(1, () => {
                        });
                    }
                }, If);
                If.pop();
                Column.pop();
                this.observeComponentCreation2((elmtId, isInitialRender) => {
                    Text.create(this.model.blocked(todo) ? '只读' : '›');
                    Text.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(182:9)", "entry");
                    Text.fontSize(14);
                    Text.fontColor({ "id": 16777227, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" });
                    Text.onClick(() => { this.model.start(record); });
                }, Text);
                Text.pop();
                Row.pop();
                this.observeComponentCreation2((elmtId, isInitialRender) => {
                    Divider.create();
                    Divider.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(185:7)", "entry");
                    Divider.color({ "id": 16777224, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" });
                }, Divider);
            };
            this.forEachUpdateFunction(elmtId, todo.items, forEachItemGenFunction, (record: Item) => JSON.stringify(record) + JSON.stringify(todo.lock), false, false);
        }, ForEach);
        ForEach.pop();
        this.action.bind(this)(this.model.blocked(todo) ? '＋ 写一条草稿' : '＋ 添加事项', () => { this.model.start(); }, true);
    }
    edit(parent = null) {
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            Row.create();
            Row.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(191:5)", "entry");
            Row.width('100%');
        }, Row);
        this.action.bind(this)('取消', () => { this.model.leaveDraft(true); });
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            Blank.create();
            Blank.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(193:7)", "entry");
        }, Blank);
        Blank.pop();
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            Text.create(this.model.draft?.itemId ? '编辑事项' : '添加事项');
            Text.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(194:7)", "entry");
            Text.fontWeight(FontWeight.Medium);
            Text.fontColor({ "id": 16777223, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" });
        }, Text);
        Text.pop();
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            Blank.create();
            Blank.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(195:7)", "entry");
        }, Blank);
        Blank.pop();
        this.action.bind(this)('完成', () => { this.model.save(); }, true, !!this.model.editingText.trim() && !this.model.conflict);
        Row.pop();
        this.small.bind(this)((this.model.current()?.title ?? '') + (this.model.draft?.lease ? '  ·  已锁定 Todo' : '  ·  本机草稿'));
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            If.create();
            if (this.model.conflict) {
                this.ifElseBranchUpdateFunction(0, () => {
                    this.notice.bind(this)('最新内容\n' + this.model.conflict);
                    this.action.bind(this)('确认保存合并后的草稿', () => { this.model.confirmMerge(); }, true, !!this.model.editingText.trim());
                });
            }
            else {
                this.ifElseBranchUpdateFunction(1, () => {
                });
            }
        }, If);
        If.pop();
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            TextArea.create({ text: this.model.editingText, placeholder: '写下你要做的事…' });
            TextArea.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(203:5)", "entry");
            TextArea.backgroundColor({ "id": 16777226, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" });
            TextArea.fontColor({ "id": 16777223, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" });
            TextArea.fontSize(18);
            TextArea.height(270);
            TextArea.defaultFocus(true);
            TextArea.enabled(!this.model.busy && !this.model.draft?.pending);
            TextArea.onChange((v: string) => { this.model.changeText(v); });
        }, TextArea);
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            If.create();
            if (this.model.draft?.pending) {
                this.ifElseBranchUpdateFunction(0, () => {
                    this.small.bind(this)('上次保存等待确认，点「完成」重试。');
                });
            }
            else {
                this.ifElseBranchUpdateFunction(1, () => {
                });
            }
        }, If);
        If.pop();
        this.action.bind(this)('保留草稿并返回', () => { this.model.leaveDraft(false); });
    }
    read(todo: Todo, parent = null) {
        this.backbar.bind(this)('事项详情');
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            If.create();
            if (this.model.blocked(todo)) {
                this.ifElseBranchUpdateFunction(0, () => {
                    this.notice.bind(this)(todo.lock!.name + '正在编辑 · 只读');
                });
            }
            else {
                this.ifElseBranchUpdateFunction(1, () => {
                });
            }
        }, If);
        If.pop();
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            ForEach.create();
            const forEachItemGenFunction = _item => {
                const record = _item;
                this.observeComponentCreation2((elmtId, isInitialRender) => {
                    Text.create(record.text);
                    Text.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(215:7)", "entry");
                    Text.fontSize(18);
                    Text.fontColor({ "id": 16777223, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" });
                    Text.width('100%');
                }, Text);
                Text.pop();
                this.observeComponentCreation2((elmtId, isInitialRender) => {
                    If.create();
                    if (!this.model.blocked(todo)) {
                        this.ifElseBranchUpdateFunction(0, () => {
                            this.action.bind(this)('编辑', () => { this.model.start(record); });
                        });
                    }
                    else {
                        this.ifElseBranchUpdateFunction(1, () => {
                        });
                    }
                }, If);
                If.pop();
            };
            this.forEachUpdateFunction(elmtId, todo.items.filter((r: Item) => r.id === this.model.readId), forEachItemGenFunction, (record: Item) => JSON.stringify(record) + JSON.stringify(todo.lock), false, false);
        }, ForEach);
        ForEach.pop();
    }
    members(todo: Todo, parent = null) {
        this.backbar.bind(this)('协作成员');
        this.heading.bind(this)(todo.title);
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            ForEach.create();
            const forEachItemGenFunction = _item => {
                const user = _item;
                this.observeComponentCreation2((elmtId, isInitialRender) => {
                    Row.create();
                    Row.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(224:7)", "entry");
                    Row.width('100%');
                    Row.constraintSize({ minHeight: 44 });
                }, Row);
                this.observeComponentCreation2((elmtId, isInitialRender) => {
                    Text.create(user.name);
                    Text.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(225:9)", "entry");
                    Text.fontSize(16);
                    Text.fontColor({ "id": 16777223, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" });
                }, Text);
                Text.pop();
                this.observeComponentCreation2((elmtId, isInitialRender) => {
                    Blank.create();
                    Blank.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(226:9)", "entry");
                }, Blank);
                Blank.pop();
                this.observeComponentCreation2((elmtId, isInitialRender) => {
                    If.create();
                    if (user.id === todo.ownerId) {
                        this.ifElseBranchUpdateFunction(0, () => {
                            this.small.bind(this)('创建者');
                        });
                    }
                    else if (this.model.owner(todo)) {
                        this.ifElseBranchUpdateFunction(1, () => {
                            this.action.bind(this)('移除', () => {
                                this.getUIContext().showAlertDialog({
                                    title: '移除' + user.name + '？', message: '此成员将失去对此 Todo 的访问权限。',
                                    primaryButton: { value: '取消', action: () => { } },
                                    secondaryButton: { value: '移除成员', action: () => { this.model.removeMember(user.id); } }
                                });
                            });
                        });
                    }
                    else {
                        this.ifElseBranchUpdateFunction(2, () => {
                        });
                    }
                }, If);
                If.pop();
                Row.pop();
            };
            this.forEachUpdateFunction(elmtId, todo.members, forEachItemGenFunction, (user: User) => user.id, false, false);
        }, ForEach);
        ForEach.pop();
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            If.create();
            if (this.model.owner(todo)) {
                this.ifElseBranchUpdateFunction(0, () => {
                    this.action.bind(this)('生成邀请码', () => { this.model.invite(); }, true);
                    this.observeComponentCreation2((elmtId, isInitialRender) => {
                        If.create();
                        if (this.model.code) {
                            this.ifElseBranchUpdateFunction(0, () => {
                                this.small.bind(this)('让对方在面板点「加入协作」输入此码，24 小时内有效。长按可复制。');
                                this.observeComponentCreation2((elmtId, isInitialRender) => {
                                    Text.create(this.model.code);
                                    Text.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(243:9)", "entry");
                                    Text.fontSize(22);
                                    Text.fontColor({ "id": 16777219, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" });
                                    Text.copyOption(CopyOptions.LocalDevice);
                                }, Text);
                                Text.pop();
                            });
                        }
                        else {
                            this.ifElseBranchUpdateFunction(1, () => {
                            });
                        }
                    }, If);
                    If.pop();
                });
            }
            else {
                this.ifElseBranchUpdateFunction(1, () => {
                });
            }
        }, If);
        If.pop();
    }
    initialRender() {
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            Scroll.create();
            Scroll.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(249:5)", "entry");
            Scroll.width('100%');
            Scroll.height('100%');
            Scroll.align(Alignment.Top);
            Scroll.backgroundColor({ "id": 16777226, "type": 10001, params: [], "bundleName": "com.togetherkeep.harmony", "moduleName": "entry" });
        }, Scroll);
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            Column.create({ space: 12 });
            Column.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(250:7)", "entry");
            Column.width('100%');
            Column.padding(16);
            Column.alignItems(HorizontalAlign.Start);
        }, Column);
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            If.create();
            if (this.model.page !== 'auth' && !this.model.online) {
                this.ifElseBranchUpdateFunction(0, () => {
                    this.notice.bind(this)('正在连接服务 · 当前显示上次同步内容');
                });
            }
            else {
                this.ifElseBranchUpdateFunction(1, () => {
                });
            }
        }, If);
        If.pop();
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            If.create();
            if (this.model.error) {
                this.ifElseBranchUpdateFunction(0, () => {
                    this.notice.bind(this)(this.model.error);
                });
            }
            else {
                this.ifElseBranchUpdateFunction(1, () => {
                });
            }
        }, If);
        If.pop();
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            If.create();
            if (this.model.page === 'auth') {
                this.ifElseBranchUpdateFunction(0, () => {
                    this.auth.bind(this)();
                });
            }
            else if (this.model.page === 'board') {
                this.ifElseBranchUpdateFunction(1, () => {
                    this.board.bind(this)();
                });
            }
            else if (this.model.page === 'detail' && this.model.current()) {
                this.ifElseBranchUpdateFunction(2, () => {
                    this.detail.bind(this)(this.model.current()!);
                });
            }
            else if (this.model.page === 'editor') {
                this.ifElseBranchUpdateFunction(3, () => {
                    this.edit.bind(this)();
                });
            }
            else if (this.model.page === 'read' && this.model.current()) {
                this.ifElseBranchUpdateFunction(4, () => {
                    this.read.bind(this)(this.model.current()!);
                });
            }
            else if (this.model.page === 'members' && this.model.current()) {
                this.ifElseBranchUpdateFunction(5, () => {
                    this.members.bind(this)(this.model.current()!);
                });
            }
            else if (this.model.page === 'account') {
                this.ifElseBranchUpdateFunction(6, () => {
                    this.backbar.bind(this)('账号');
                    this.heading.bind(this)(this.model.username);
                    this.small.bind(this)(this.model.endpoint);
                    this.action.bind(this)('退出登录', () => { this.model.logout(); });
                });
            }
            else if (this.model.page === 'create' || this.model.page === 'join') {
                this.ifElseBranchUpdateFunction(7, () => {
                    this.backbar.bind(this)(this.model.page === 'join' ? '加入协作' : '新建 Todo');
                    this.observeComponentCreation2((elmtId, isInitialRender) => {
                        TextInput.create({ text: this.input, placeholder: this.model.page === 'join' ? '邀请码' : 'Todo 标题' });
                        TextInput.debugLine("entry/src/main/ets/features/todos/presentation/TodoListScreen.ets(266:11)", "entry");
                        TextInput.defaultFocus(true);
                        TextInput.onChange((v: string) => { this.input = v; });
                    }, TextInput);
                    this.action.bind(this)(this.model.page === 'join' ? '加入' : '创建', () => {
                        this.model.createOrJoin(this.input, this.model.page === 'join');
                    }, true, !!this.input.trim());
                });
            }
            else {
                this.ifElseBranchUpdateFunction(8, () => {
                });
            }
        }, If);
        If.pop();
        Column.pop();
        Scroll.pop();
    }
    public updateStateVars(params) {
        if (params === undefined) {
            return;
        }
        if ("model" in params) {
            this.updateParam("model", params.model);
        }
    }
    rerender() {
        this.updateDirtyElements();
    }
}
