import { styleBars } from '../model/WindowLayout'
import { inbox } from '../model/TicketInbox'
import { Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit'
import { preferences } from '@kit.ArkData'
import { window } from '@kit.ArkUI'
import { setAppearance, themeNames } from '../model/Journal'

export default class EntryAbility extends UIAbility {
  private mainWindow?: window.Window

  onNewWant(want: Want): void {
    inbox.receive(want)
  }

  onCreate(want: Want): void {
    inbox.open(this.context)
    inbox.receive(want)
    try {
      const prefs = preferences.getPreferencesSync(this.context, { name: 'journal' })
      setAppearance(this.context, prefs.getSync('appearance', themeNames[0]) as string)
    } catch {
      console.warn('无法读取外观设置，使用系统主题')
    }
  }

  async onWindowStageCreate(stage: window.WindowStage): Promise<void> {
    try {
      this.mainWindow = stage.getMainWindowSync()
      await this.mainWindow.setWindowLayoutFullScreen(true)
      await this.updateBars(this.context.config)
    } catch {
      console.warn('使用默认窗口布局')
    }
    try {
      await stage.loadContent('pages/Index')
    } catch (error) {
      console.error('无法打开影见首页 ' + (error as Error).message)
    }
  }

  private async updateBars(config: Configuration): Promise<void> {
    if (!this.mainWindow) { return }
    const dark = config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK
    await styleBars(this.mainWindow, dark)
  }

  onConfigurationUpdate(config: Configuration): void {
    this.updateBars(config)
  }

  onWindowStageDestroy(): void {
    this.mainWindow = undefined
  }
}
