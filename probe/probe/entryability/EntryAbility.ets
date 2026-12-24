import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit'
import { window } from '@kit.ArkUI'
import { probe } from '../Probe'

export default class EntryAbility extends UIAbility {
  private receive(want: Want, launch: AbilityConstant.LaunchParam, via: string): void {
    if (launch.launchReasonMessage === 'ReasonMessage_SystemShare' || want.action === 'ohos.want.action.sendData') {
      probe.share(want, via)
    }
  }

  onCreate(want: Want, launch: AbilityConstant.LaunchParam): void {
    this.receive(want, launch, 'onCreate')
  }

  onNewWant(want: Want, launch: AbilityConstant.LaunchParam): void {
    this.receive(want, launch, 'onNewWant')
  }

  async onWindowStageCreate(stage: window.WindowStage): Promise<void> {
    await stage.loadContent('pages/Index')
  }
}
