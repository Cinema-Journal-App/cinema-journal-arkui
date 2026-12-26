import { bundleManager } from '@kit.AbilityKit'
import { Journal, themeNames } from '../model/Journal'
import { DavConfig, FilmProvider } from '../model/Accounts'
import { photoSummary } from '../model/TicketPhotos'
import { summary } from '../model/Transfer'
import { accent, ink, muted, paper, surface } from './Design'
import { FormSheet, PanelBar, PanelChoice, PanelHeading, PanelHint, SettingField, SettingLine, SettingRow, SyncFeedback } from './PanelParts'
import { RouteMotion, motionFor } from '../model/RouteMotion'

@Styles
function panelCard() {
  .width('100%').backgroundColor(surface).borderRadius(24)
}

@ComponentV2
export struct SettingsPanel {
  @Require @Param journal: Journal
  @Local usage: string = '暂无'

  aboutToAppear(): void { this.refreshUsage() }

  @Monitor('journal.photoRevision')
  refreshUsage(): void {
    const host = this.getUIContext().getHostContext()
    if (!host) { return }
    photoSummary(host.filesDir).then((s: string): void => { this.usage = s })
  }

  private versionName: string = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT).versionName
  private versionCode: number = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT).versionCode
  @Local private routeM: RouteMotion = new RouteMotion()

  @Computed
  get services(): string {
    if (this.journal.keys.tmdb) { return this.journal.keys.omdb ? 'TMDB / OMDb' : 'TMDB' }
    return this.journal.keys.omdb ? 'OMDb' : '未设置'
  }

  @Computed
  get readerName(): string {
    if (this.journal.settings.visionMode !== 'cloud') { return '本机 · 离线规则' }
    return this.journal.options.providers.find((p: FilmProvider): boolean =>
      p.id === this.journal.settings.visionProvider)?.shortName ?? '云端 AI'
  }

  private confirmBackup(): void {
    this.getUIContext().showAlertDialog({
      title: '导出完整备份？',
      message: '备份文件未加密，包含已配置的明文 TMDB / OMDb Key。请保存在可信位置。同步口令、识票 Key 和票根原图不会导出。',
      primaryButton: { value: '取消', action: (): void => {} },
      secondaryButton: { value: '选择位置', action: (): void => { this.journal.exportRecords('backup') } }
    })
  }

  @Builder
  syncSection() {
    PanelHeading({ caption: '同步' })
    Column() {
      SettingRow({ caption: 'WebDAV 同步', rowId: 'webdav', arrow: true,
        detailText: !this.journal.keys.sync ? '未设置' : this.journal.keys.sync.autoSync ? '自动同步' : '手动同步',
        selectRow: (): void => this.journal.panel('sync') })
      if (this.journal.keys.sync) {
        SettingLine()
        SettingRow({ caption: this.journal.syncing ? '正在同步…' : '立即同步', rowId: 'quickSync',
          glyph: $r('app.media.refresh'), canTap: !this.journal.syncing, selectRow: (): void => this.journal.syncNow() })
      }
    }.panelCard()
    SyncFeedback({ journal: this.journal })
    PanelHint({ caption: '与 iOS、安卓和网页版共用一份数据，端到端加密。' })
  }

  @Builder
  dataSection() {
    PanelHeading({ caption: '数据备份与导入' })
    Column() {
      SettingRow({ caption: '导出完整备份（含海报与设置）', rowId: 'backup', glyph: $r('app.media.action_archive'),
        selectRow: (): void => this.confirmBackup() })
      SettingLine()
      SettingRow({ caption: '导出 JSON（仅记录）', rowId: 'exportJson', glyph: $r('app.media.action_document'),
        canTap: this.journal.library.items.length > 0, selectRow: (): void => { this.journal.exportRecords('json') } })
      SettingLine()
      SettingRow({ caption: '导出 CSV（表格）', rowId: 'exportCsv', glyph: $r('app.media.action_table'),
        canTap: this.journal.library.items.length > 0, selectRow: (): void => { this.journal.exportRecords('csv') } })
      SettingLine()
      SettingRow({ caption: '导入备份 / JSON / CSV', rowId: 'importFile', glyph: $r('app.media.action_inbox'),
        selectRow: (): void => { this.journal.chooseImport() } })
      SettingLine()
      SettingRow({ caption: '票根原图留档', rowId: 'photos', detailText: this.usage })
    }.panelCard()
    if (this.journal.notice) { PanelHint({ caption: this.journal.notice }).id('transferNotice') }
    PanelHint({ caption: '完整备份含删除标记、影院校正、海报匹配、偏好与明文 TMDB / OMDb Key。同步密码、口令、识票 Key 和票根原图留在本机。' })
  }

  build() {
    NavDestination() {
      FormSheet({ journal: this.journal }) {
        Column() {
          PanelBar({ titleText: '设置', journal: this.journal, rightText: '完成', canReturn: false, done: (): void => this.journal.back() })
          Scroll() {
            Column() {
              this.syncSection()
              this.dataSection()
              PanelHeading({ caption: '识别电影票' })
              SettingRow({ caption: '识别方式', detailText: this.readerName, rowId: 'vision', arrow: true,
                selectRow: (): void => this.journal.panel('vision') }).backgroundColor(surface).borderRadius(24)
              PanelHint({ caption: '新增记录时可从取票截图或纸质票自动填写，支持本机识别和云端视觉模型。' })
              PanelHeading({ caption: '海报与评分' })
              SettingRow({ caption: '影片服务 Key', rowId: 'movieKeys', detailText: this.services, arrow: true,
                selectRow: (): void => this.journal.panel('keys') }).backgroundColor(surface).borderRadius(24)
              PanelHeading({ caption: '外观' })
              Column() {
                PanelChoice({ labels: themeNames, chosen: this.journal.appearance, idPrefix: 'theme',
                  selectOption: (name: string): void => this.journal.changeTheme(name) })
              }.panelCard().padding(8)
              PanelHeading({ caption: '关于' })
              Column() {
                SettingRow({ caption: '观影记录', rowId: 'recordCount', detailText: this.journal.library.items.length + ' 场' })
                SettingLine()
                SettingRow({ caption: '影见 · HarmonyOS', rowId: 'version', detailText: this.versionName })
                SettingLine()
                SettingRow({ caption: '构建号', rowId: 'buildNumber', detailText: String(this.versionCode) })
                SettingLine()
                SettingRow({ caption: '隐私政策', rowId: 'privacyPolicy', arrow: true,
                  selectRow: (): void => this.journal.panel('privacy') })
                SettingLine()
                SettingRow({ caption: '素材与第三方说明', rowId: 'credits', arrow: true,
                  selectRow: (): void => this.journal.panel('credits') })
              }.panelCard()
            }.alignItems(HorizontalAlign.Start).constraintSize({ maxWidth: 720 }).width('100%')
            .padding({ left: 16, right: 16, bottom: this.journal.panelBottom + 48 })
          }.width('100%').layoutWeight(1).enabled(!this.journal.busy).id('settingsScroll')
        }.backgroundColor(paper).width('100%').height('100%')
      }
    }.hideTitleBar(true).mode(this.journal.largeWindow ? NavDestinationMode.DIALOG : NavDestinationMode.STANDARD)
    .onBackPressed((): boolean => false)
    .onReady((ctx: NavDestinationContext): void => {
      this.routeM = motionFor(ctx.navDestinationId ?? '')
    })
    .translate({ x: this.routeM.dx, y: this.routeM.dy })
    .brightness(1 - 0.16 * this.routeM.dim)
    .shadow(this.routeM.shadow > 0.001
      ? { radius: 26 * this.routeM.shadow, offsetX: -10 * this.routeM.shadow, color: '#47000000' }
      : { radius: 0, color: Color.Transparent })
  }
}

@ComponentV2
export struct ImportPanel {
  @Require @Param journal: Journal
  @Local private routeM: RouteMotion = new RouteMotion()

  private replace(): void {
    this.getUIContext().showAlertDialog({
      title: '替换全部 ' + this.journal.library.items.length + ' 场记录？',
      message: '将保留并合并海报与影院校正。被移除的场次会产生删除标记，下次同步也会从其他设备删除。',
      primaryButton: { value: '返回', action: (): void => {} },
      secondaryButton: { value: '确认替换', fontColor: '#C33E30', action: (): void => { this.journal.importRecords(true) } }
    })
  }

  build() {
    NavDestination() {
      FormSheet({ journal: this.journal }) {
        Column() {
          PanelBar({ titleText: '导入预览', journal: this.journal, rightText: '取消', canReturn: false, done: (): void => this.journal.back() })
          Scroll() {
            Column() {
              if (this.journal.preview) {
                PanelHeading({ caption: this.journal.preview.typeName })
                Text(summary(this.journal.preview, this.journal.keys.sync?.syncAPIKeys === true))
                  .fontSize(16).fontColor(ink).lineHeight(25).padding(17).panelCard().id('importSummary')
                PanelHeading({ caption: '导入方式' })
                Column() {
                  SettingRow({ caption: '合并导入', rowId: 'merge', glyph: $r('app.media.action_inbox'),
                    selectRow: (): void => { this.journal.importRecords(false) } })
                  SettingLine()
                  SettingRow({ caption: '替换全部记录…', rowId: 'replace', danger: true, selectRow: (): void => this.replace() })
                }.panelCard()
                PanelHint({ caption: '合并会保留本机记录，按片名、日期、影院、座位去重。' })
              }
            }.alignItems(HorizontalAlign.Start).constraintSize({ maxWidth: 720 }).width('100%')
            .padding({ left: 16, right: 16, bottom: this.journal.panelBottom + 48 })
          }.width('100%').layoutWeight(1).align(Alignment.Top).enabled(!this.journal.busy)
        }.backgroundColor(paper).width('100%').height('100%')
      }
    }.hideTitleBar(true).mode(this.journal.largeWindow ? NavDestinationMode.DIALOG : NavDestinationMode.STANDARD)
    .onBackPressed((): boolean => false)
    .onWillDisappear((): void => { this.journal.preview = undefined })
    .onReady((ctx: NavDestinationContext): void => {
      this.routeM = motionFor(ctx.navDestinationId ?? '')
    })
    .translate({ x: this.routeM.dx, y: this.routeM.dy })
    .brightness(1 - 0.16 * this.routeM.dim)
    .shadow(this.routeM.shadow > 0.001
      ? { radius: 26 * this.routeM.shadow, offsetX: -10 * this.routeM.shadow, color: '#47000000' }
      : { radius: 0, color: Color.Transparent })
  }
}

@ComponentV2
struct DavSwitch {
  @Require @Param caption: string
  @Require @Param switchId: string
  @Require @Param active: boolean
  @Event change: (on: boolean) => void = () => {}

  build() {
    Row() {
      Text(this.caption).fontColor(ink).fontSize(16).layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: this.active }).selectedColor(accent)
        .accessibilityText(this.caption).id(this.switchId).onChange((on: boolean): void => this.change(on))
    }.padding({ left: 16, right: 16 }).constraintSize({ minHeight: 54 }).width('100%')
  }
}

@ComponentV2
export struct SyncPanel {
  @Require @Param journal: Journal
  @Local address: string = ''
  @Local accountName: string = ''
  @Local appPassword: string = ''
  @Local phrase: string = ''
  @Local auto: boolean = false
  @Local includeKeys: boolean = false
  @Local private routeM: RouteMotion = new RouteMotion()

  aboutToAppear(): void {
    const config = this.journal.keys.sync
    if (!config) { return }
    this.address = config.url
    this.accountName = config.username
    this.appPassword = config.password
    this.phrase = config.passphrase
    this.auto = config.autoSync
    this.includeKeys = config.syncAPIKeys
  }

  @Computed
  get ready(): boolean {
    return !!this.address.trim() && !!this.accountName.trim() && !!this.appPassword && !!this.phrase
  }

  private save(now: boolean): void {
    if (!this.ready) { return }
    const config: DavConfig = {
      url: this.address.trim(), username: this.accountName.trim(), password: this.appPassword,
      passphrase: this.phrase, autoSync: this.auto, syncAPIKeys: this.includeKeys
    }
    this.journal.configure(config, now)
  }

  build() {
    NavDestination() {
      FormSheet({ journal: this.journal }) {
        Column() {
          PanelBar({ titleText: 'WebDAV 同步', journal: this.journal, allowSave: this.ready, done: (): void => this.save(false) })
          SyncFeedback({ journal: this.journal }).constraintSize({ maxWidth: 720 }).padding({ left: 16, right: 16 })
          Scroll() {
            Column() {
              PanelHeading({ caption: 'WebDAV 服务器' })
              Column() {
                SettingField({ caption: 'WebDAV 地址', keyName: 'davUrl', currentText: this.address, isAddress: true,
                  update: (s: string): void => { this.address = s } })
                SettingLine()
                SettingField({ caption: '用户名', keyName: 'davUser', currentText: this.accountName,
                  update: (s: string): void => { this.accountName = s } })
                SettingLine()
                SettingField({ caption: '应用密码', keyName: 'davPassword', currentText: this.appPassword, secret: true,
                  update: (s: string): void => { this.appPassword = s } })
              }.panelCard()
              PanelHint({ caption: '使用 HTTPS 目录地址。坚果云等请在网页端生成应用密码。切换账号会保留本机片库。' })
              PanelHeading({ caption: '端到端加密' })
              SettingField({ caption: '同步口令', keyName: 'davPhrase', currentText: this.phrase, secret: true,
                update: (s: string): void => { this.phrase = s } }).backgroundColor(surface).borderRadius(24)
              PanelHint({ caption: '所有设备使用同一口令。口令只在本地加解密，遗失后无法恢复网盘数据。' })
              Column() {
                DavSwitch({ caption: '自动同步', switchId: 'autoSync', active: this.auto,
                  change: (on: boolean): void => { this.auto = on } })
                SettingLine()
                DavSwitch({ caption: '同步 TMDB / OMDb Key', switchId: 'syncKeys', active: this.includeKeys,
                  change: (on: boolean): void => { this.includeKeys = on } })
              }.panelCard().margin({ top: 18 })
              PanelHint({ caption: '自动同步会在打开应用、回到前台或修改记录后运行。开启 Key 同步后，修改和清空会同步到其他设备。关闭后保留网盘已有的 Key。' })
              SettingRow({ caption: this.journal.syncing ? '正在同步…' : '立即同步', rowId: 'syncNow',
                glyph: $r('app.media.refresh'), canTap: this.ready && !this.journal.syncing,
                selectRow: (): void => this.save(true) }).backgroundColor(surface).borderRadius(24).margin({ top: 18 })
            }.alignItems(HorizontalAlign.Start).constraintSize({ maxWidth: 720 }).width('100%')
            .padding({ left: 16, right: 16, bottom: this.journal.panelBottom + 48 })
          }.width('100%').layoutWeight(1).align(Alignment.Top).enabled(!this.journal.busy).id('panelScroll')
        }.backgroundColor(paper).width('100%').height('100%')
      }
    }.hideTitleBar(true).mode(this.journal.largeWindow ? NavDestinationMode.DIALOG : NavDestinationMode.STANDARD)
    .onBackPressed((): boolean => false)
    .onReady((ctx: NavDestinationContext): void => {
      this.routeM = motionFor(ctx.navDestinationId ?? '')
    })
    .translate({ x: this.routeM.dx, y: this.routeM.dy })
    .brightness(1 - 0.16 * this.routeM.dim)
    .shadow(this.routeM.shadow > 0.001
      ? { radius: 26 * this.routeM.shadow, offsetX: -10 * this.routeM.shadow, color: '#47000000' }
      : { radius: 0, color: Color.Transparent })
  }
}
