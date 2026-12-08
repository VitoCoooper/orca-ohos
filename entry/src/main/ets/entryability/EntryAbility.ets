import { Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit'
import { window } from '@kit.ArkUI'
import { launchIntents } from './LaunchIntents'

export default class EntryAbility extends UIAbility {
  private receiveIntent(want: Want): void {
    if (want.uri?.startsWith('orca://') && want.uri.length <= 32768) launchIntents.submit(want.uri)
  }

  onCreate(want: Want): void { this.receiveIntent(want) }
  onNewWant(want: Want): void { this.receiveIntent(want) }
  onForeground(): void { AppStorage.setOrCreate('orcaForeground', true) }
  onBackground(): void { AppStorage.setOrCreate('orcaForeground', false) }

  onConfigurationUpdate(configuration: Configuration): void {
    AppStorage.setOrCreate('orcaDark', configuration.colorMode !== ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT)
  }

  onWindowStageCreate(stage: window.WindowStage): void {
    this.onConfigurationUpdate(this.context.config)
    stage.loadContent('pages/OrcaHome')
  }
}
