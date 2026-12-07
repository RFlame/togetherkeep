if (!("finalizeConstruction" in ViewPU.prototype)) {
    Reflect.set(ViewPU.prototype, "finalizeConstruction", () => { });
}
import { LocalTodoRepository } from "@normalized:N&&&entry/src/main/ets/features/todos/data/LocalTodoRepository&";
import { TodoListModel } from "@normalized:N&&&entry/src/main/ets/features/todos/presentation/TodoListModel&";
import { TodoListScreen } from "@normalized:N&&&entry/src/main/ets/features/todos/presentation/TodoListScreen&";
class Index extends ViewV2 {
    constructor(parent, params, __localStorage, elmtId = -1, paramsLambda, extraInfo) {
        super(parent, elmtId, extraInfo);
        this.model = undefined;
        this.error = '';
        this.finalizeConstruction();
    }
    public resetStateVarsOnReuse(params: Object): void {
        this.model = undefined;
        this.error = '';
    }
    @Local
    model: TodoListModel | undefined;
    @Local
    error: string;
    aboutToAppear(): void {
        try {
            const context = this.getUIContext().getHostContext();
            if (!context)
                throw new Error('应用上下文暂不可用');
            this.model = new TodoListModel(new LocalTodoRepository(context));
            this.model.foreground(true);
        }
        catch (e) {
            this.error = '打开本机数据失败。' + (e as Error).message;
        }
    }
    onPageShow(): void { this.model?.foreground(true); }
    onPageHide(): void { this.model?.foreground(false); }
    aboutToDisappear(): void { this.model?.foreground(false); }
    onBackPress(): boolean { return this.model?.back() ?? false; }
    initialRender() {
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            Column.create();
            Column.debugLine("entry/src/main/ets/pages/Index.ets(25:5)", "entry");
            Column.width('100%');
            Column.height('100%');
        }, Column);
        this.observeComponentCreation2((elmtId, isInitialRender) => {
            If.create();
            if (this.model !== undefined) {
                this.ifElseBranchUpdateFunction(0, () => {
                    {
                        this.observeComponentCreation2((elmtId, isInitialRender) => {
                            if (isInitialRender) {
                                let componentCall = new TodoListScreen(this, { model: this.model }, undefined, elmtId, () => { }, { page: "entry/src/main/ets/pages/Index.ets", line: 26, col: 39 });
                                ViewV2.create(componentCall);
                                let paramsLambda = () => {
                                    return {
                                        model: this.model
                                    };
                                };
                                componentCall.paramsGenerator_ = paramsLambda;
                            }
                            else {
                                this.updateStateVarsOfChildByElmtId(elmtId, {
                                    model: this.model
                                });
                            }
                        }, { name: "TodoListScreen" });
                    }
                });
            }
            else {
                this.ifElseBranchUpdateFunction(1, () => {
                    this.observeComponentCreation2((elmtId, isInitialRender) => {
                        Text.create(this.error);
                        Text.debugLine("entry/src/main/ets/pages/Index.ets(27:14)", "entry");
                        Text.padding(16);
                    }, Text);
                    Text.pop();
                });
            }
        }, If);
        If.pop();
        Column.pop();
    }
    rerender() {
        this.updateDirtyElements();
    }
    static getEntryName(): string {
        return "Index";
    }
}
registerNamedRoute(() => new Index(undefined, {}), "", { bundleName: "com.togetherkeep.harmony", moduleName: "entry", pagePath: "pages/Index", pageFullPath: "entry/src/main/ets/pages/Index", integratedHsp: "false", moduleType: "followWithHap" });
