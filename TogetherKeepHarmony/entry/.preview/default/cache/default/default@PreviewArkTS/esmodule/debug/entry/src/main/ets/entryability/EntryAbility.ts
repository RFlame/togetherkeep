import UIAbility from "@ohos:app.ability.UIAbility";
import type window from "@ohos:window";
import hilog from "@ohos:hilog";
export default class EntryAbility extends UIAbility {
    onWindowStageCreate(stage: window.WindowStage): void {
        stage.loadContent('pages/Index', (error) => {
            if (error.code) {
                hilog.error(0x0000, 'EntryAbility', 'Could not load the task screen: %{public}d', error.code);
            }
        });
    }
}
