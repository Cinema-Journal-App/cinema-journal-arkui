import { Journal } from '../model/Journal'
import { allowedEndpoint, checkService, FilmProvider, ReaderConfig, ServiceResult } from '../model/Accounts'
import { accent, ink, line, paper, surface } from './Design'
import { FormSheet, PanelBar, PanelChoice, PanelHeading, PanelHint, SettingField, SettingLine, SettingRow } from './PanelParts'
import { RouteMotion, motionFor } from '../model/RouteMotion'

@Styles
function keyCard() {
  .width('100%').borderRadius(24).backgroundColor(surface)
}

@ComponentV2
struct ServiceCheckRow {
  @Require @Param service: string
  @Require @Param secret: string
  @Param provider: FilmProvider | undefined = undefined
  @Param gateway: string = ''
  @Param modelName: string = ''
  @Event selectModel: (name: string) => void = () => {}
  @Local checking: boolean = false
  @Local result?: ServiceResult
  private generation: number = 0

  @Monitor('secret', 'provider', 'gateway', 'modelName')
  clearResult(): void {
    this.generation++
    this.result = undefined
    this.checking = false
  }

  private models(): MenuElement[] {
    return (this.result?.models ?? []).map((name: string): MenuElement => {
      return { value: name, action: (): void => this.selectModel(name) }
    })
  }

  private async check(): Promise<void> {
    const current = this.generation
    this.checking = true
    let reader: ReaderConfig | undefined
    if (this.provider) {
      reader = { provider: this.provider.id, apiKey: this.secret.trim(), model: this.modelName.trim() }
      if (this.provider.isCustom) { reader.baseURL = this.gateway.trim() }
    }
    const result = await checkService(this.service, this.secret, reader)
    if (current !== this.generation) { return }
    this.checking = false
    this.result = result
  }

  build() {
    Column() {
      SettingLine()
      SettingRow({ caption: this.checking ? '正在检查…' : '检查 Key', rowId: this.service,
        glyph: $r('app.media.action_verified'),
        canTap: !this.checking && !!this.secret.trim() && (!this.provider?.isCustom || allowedEndpoint(this.gateway)),
        selectRow: (): void => { this.check() } })
      if (this.result) {
        PanelHint({ caption: this.result.message, failed: this.result.failed }).margin({ bottom: 12 }).id(this.service + 'Result')
        if (this.result.models.length > 0) {
          Button('从 ' + this.result.models.length + ' 个可用模型中选择').fontColor(accent)
            .backgroundColor(Color.Transparent).bindMenu(this.models())
        }
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}

@ComponentV2
export struct KeysPanel {
  @Require @Param journal: Journal
  @Local tmdb?: string
  @Local omdb?: string
  @Local private routeM: RouteMotion = new RouteMotion()

  build() {
    NavDestination() {
      FormSheet({ journal: this.journal }) {
        Column() {
          PanelBar({ journal: this.journal, titleText: '海报与评分',
            done: (): void => { this.journal.saveMovieKeys(this.tmdb, this.omdb) } })
          Scroll() {
            Column() {
              PanelHeading({ caption: '海报 · TMDB' })
              Column() {
                SettingField({ caption: 'TMDB API Key（v3）', keyName: 'tmdb', secret: true,
                  currentText: this.tmdb ?? this.journal.keys.tmdb, update: (text: string): void => { this.tmdb = text } })
                ServiceCheckRow({ service: 'checkTmdb', secret: this.tmdb ?? this.journal.keys.tmdb })
              }.keyCard()
              PanelHint({ caption: '可在 themoviedb.org 申请 v3 API Key。' })
              PanelHeading({ caption: 'IMDb 评分 · OMDb' })
              Column() {
                SettingField({ caption: 'OMDb API Key（可不填）', keyName: 'omdb', secret: true,
                  currentText: this.omdb ?? this.journal.keys.omdb, update: (text: string): void => { this.omdb = text } })
                ServiceCheckRow({ service: 'checkOmdb', secret: this.omdb ?? this.journal.keys.omdb })
              }.keyCard()
              PanelHint({ caption: '可在 omdbapi.com 申请，用于 IMDb、烂番茄和 Metacritic 评分。' })
              PanelHint({ caption: this.journal.keys.sync?.syncAPIKeys ?
                '已开启 Key 同步。清空后保存，也会在其他设备清空。' : 'Key 仅保存在本机安全存储中。' })
            }.alignItems(HorizontalAlign.Start).width('100%').constraintSize({ maxWidth: 720 })
            .padding({ left: 16, right: 16, bottom: this.journal.panelBottom + 48 })
          }.width('100%').layoutWeight(1).align(Alignment.Top).enabled(!this.journal.busy)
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
export struct VisionPanel {
  @Require @Param journal: Journal
  @Local cloud: boolean = false
  @Local providerId: string = 'deepseek'
  @Local gateway: string = ''
  @Local apiKey: string = ''
  @Local modelName: string = ''
  @Local private routeM: RouteMotion = new RouteMotion()
  private secrets: Record<string, string> = {}
  private models: Record<string, string> = {}

  aboutToAppear(): void {
    const settings = this.journal.settings
    this.cloud = settings.visionMode === 'cloud'
    this.providerId = settings.visionProvider ?? 'deepseek'
    this.gateway = settings.visionCustomBaseURL ?? ''
    this.secrets = JSON.parse(JSON.stringify(this.journal.keys.vision)) as Record<string, string>
    if (settings.visionModels) {
      this.models = JSON.parse(JSON.stringify(settings.visionModels)) as Record<string, string>
    }
    this.apiKey = this.secrets[this.providerId] ?? ''
    this.modelName = this.models[this.providerId] ?? ''
  }

  @Computed
  get provider(): FilmProvider {
    return this.journal.options.providers.find((p: FilmProvider): boolean => p.id === this.providerId) ??
      this.journal.options.providers[0]
  }

  private rememberProvider(): void {
    this.secrets[this.providerId] = this.apiKey.trim()
    this.models[this.providerId] = this.modelName.trim()
  }

  private providers(): MenuElement[] {
    return this.journal.options.providers.map((provider: FilmProvider): MenuElement => {
      return { value: provider.name, action: (): void => {
        this.rememberProvider()
        this.providerId = provider.id
        this.apiKey = this.secrets[provider.id] ?? ''
        this.modelName = this.models[provider.id] ?? ''
      } }
    })
  }

  @Computed
  get validGateway(): boolean {
    return !this.cloud || !this.provider.isCustom || !this.gateway.trim() || allowedEndpoint(this.gateway)
  }

  private save(): void {
    this.rememberProvider()
    const keepModels: Record<string, string> = {}
    const keepKeys: Record<string, string> = {}
    this.journal.options.providers.forEach((p: FilmProvider): void => {
      if (this.models[p.id]) { keepModels[p.id] = this.models[p.id] }
      if (this.secrets[p.id]) { keepKeys[p.id] = this.secrets[p.id] }
    })
    this.journal.saveVision(this.cloud ? 'cloud' : 'local', this.providerId, this.gateway, keepModels, keepKeys)
  }

  @Builder
  services() {
    PanelHeading({ caption: '云端视觉模型' })
    Column() {
      Row() {
        Text('服务商').fontColor(ink).fontSize(16).layoutWeight(1)
        Text(this.provider.shortName + '  ›').fontColor(accent).fontSize(15)
      }.padding({ left: 16, right: 16 }).height(52).width('100%').bindMenu(this.providers()).id('provider')
      if (this.provider.isCustom) {
        SettingLine()
        SettingField({ caption: 'OpenAI 兼容地址（含 /v1）', keyName: 'baseURL', isAddress: true,
          currentText: this.gateway, update: (text: string): void => { this.gateway = text } })
      }
      SettingLine()
      SettingField({ caption: this.provider.shortName + ' API Key', keyName: 'visionKey', secret: true,
        currentText: this.apiKey, update: (text: string): void => { this.apiKey = text } })
      SettingLine()
      SettingField({ caption: this.provider.defaultModel ? '模型 · 默认 ' + this.provider.defaultModel : '模型名称',
        keyName: 'visionModel', currentText: this.modelName, update: (text: string): void => { this.modelName = text } })
      ServiceCheckRow({ service: 'checkVision', secret: this.apiKey, provider: this.provider, gateway: this.gateway,
        modelName: this.modelName, selectModel: (s: string): void => { this.modelName = s } })
    }.keyCard()
    if (this.provider.models.length > 0) {
      PanelHint({ caption: '推荐模型' })
      Scroll() {
        Row({ space: 8 }) {
          ForEach(this.provider.models, (name: string) => {
            Button(name).fontSize(13).backgroundColor(surface).fontColor(ink)
              .border({ width: 1, color: (this.modelName || this.provider.defaultModel) === name ? accent : line })
              .onClick((): void => { this.modelName = name })
          }, (name: string): string => name)
        }
      }.scrollable(ScrollDirection.Horizontal).width('100%').align(Alignment.Start).margin({ top: 12 })
    }
  }

  build() {
    NavDestination() {
      FormSheet({ journal: this.journal }) {
        Column() {
          PanelBar({ journal: this.journal, titleText: '识别电影票', allowSave: this.validGateway, done: (): void => this.save() })
          Scroll() {
            Column() {
              PanelHeading({ caption: '识别方式' })
              Column() {
                PanelChoice({ labels: ['本机识别', '云端 AI'], chosen: this.cloud ? '云端 AI' : '本机识别', idPrefix: 'visionMode',
                  selectOption: (name: string): void => { this.cloud = name === '云端 AI' } })
              }.keyCard().padding(8)
              PanelHint({ caption: this.cloud ? '识别时将遮住检测到的票码，把处理后的图片和票面文字发送给所选服务商。遮盖失败时只用本机识别。识票 Key 仅存本机，检查 Key 只查询可用模型。' : '票面图片和文字留在本机，可离线识别，无需 API Key。' })
              if (this.cloud) {
                this.services()
              } else {
                PanelHeading({ caption: '当前本机引擎' })
                SettingRow({ caption: '本机规则解析', rowId: 'localEngine', detailText: 'Core Vision Kit',
                  glyph: $r('app.media.action_scan') }).backgroundColor(surface).borderRadius(24)
                PanelHint({ caption: '从票面提取片名、日期、影院、座位和票价。带问号的内容请对照原图核对后再保存。' })
              }
              if (!this.validGateway) { PanelHint({ caption: '请填写有效的自定义 HTTPS 地址，或清空地址。', failed: true }) }
            }.alignItems(HorizontalAlign.Start).width('100%').constraintSize({ maxWidth: 720 })
            .padding({ left: 16, right: 16, bottom: this.journal.panelBottom + 48 })
          }.width('100%').layoutWeight(1).align(Alignment.Top).enabled(!this.journal.busy)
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
