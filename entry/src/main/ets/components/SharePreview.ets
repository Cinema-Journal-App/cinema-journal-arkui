import { FormSheet } from './PanelParts'
import { common } from '@kit.AbilityKit'
import { fileUri } from '@kit.CoreFileKit'
import { Journal } from '../model/Journal'
import { YearBlock } from '../model/Library'
import { CardLayout, ReportArt, ShareImage } from '../model/ShareArt'
import { artwork, renderPng, savePng, sendPng } from '../model/Share'
import { ReviewSwitch } from './StatsCharts'
import { accent, BarAction, Chevron, iconColor, ink, isDark, line, onAccent, paper, surface } from './Design'
import { RouteMotion, motionFor } from '../model/RouteMotion'

@ComponentV2
export struct SharePreview {
  @Require @Param journal: Journal
  @Local year: number = 0
  @Local styleIndex: number = 0
  @Local variant: CardLayout = CardLayout.Portrait
  @Local preview?: ShareImage
  @Local failed: boolean = false
  @Local span: number = 0
  @Local saving: boolean = false
  private request: number = 0
  private photos?: ReportArt
  private host: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext
  private scroll: Scroller = new Scroller()
  @Local private routeM: RouteMotion = new RouteMotion()

  aboutToAppear(): void {
    this.year = this.journal.shareYear
    this.variant = this.year ? CardLayout.Annual : CardLayout.Portrait
    this.styleIndex = isDark(this.getUIContext()) ? 0 : 1
    this.refresh()
  }

  aboutToDisappear(): void { this.request++ }

  @Monitor('journal.library')
  refresh(): void {
    this.photos = undefined
    this.draw()
  }

  private async draw(): Promise<void> {
    const key = ++this.request
    this.failed = false
    this.preview = undefined
    try {
      if (!this.photos) {
        const stats = this.year ? await this.journal.statistics(this.year) : undefined
        const art = await artwork(this.host.cacheDir, this.journal.library, this.journal.options,
          this.journal.byId.get(this.journal.shareID), stats)
        if (key !== this.request) { return }
        this.photos = art
      }
      const file = await renderPng(this.host, this.photos, this.variant, this.styleIndex === 0)
      if (key === this.request) { this.preview = file }
    } catch {
      if (key === this.request) { this.failed = true }
    }
  }

  private notifyUser(message: string): void {
    try { this.getUIContext().getPromptAction().showToast({ message: message }) }
    catch { this.journal.problem = message }
  }

  private async save(): Promise<void> {
    if (!this.preview || this.saving) { return }
    this.saving = true
    try {
      await savePng(this.host, this.preview)
      this.notifyUser('已保存到相册')
    } catch (error) {
      this.notifyUser((error as Error).message)
    } finally { this.saving = false }
  }

  private async share(): Promise<void> {
    if (!this.preview) { return }
    try { await sendPng(this.host, this.preview, this.year ? this.year + ' 年度观影报告' : '影见 · 观影票根') }
    catch (error) { this.notifyUser((error as Error).message) }
  }

  private years(): MenuElement[] {
    return this.journal.library.sections.map((s: YearBlock): MenuElement => {
      return { value: s.year + ' 年', action: (): void => {
        if (s.year !== this.year) { this.year = s.year; this.refresh() }
      } }
    })
  }

  @Builder
  header() {
    Stack() {
      Text(this.year ? this.year + ' 年度报告' : '分享票根').fontSize(17).fontWeight(600).fontColor(ink)
      BarAction({ actionId: 'shareDone', caption: '完成', act: (): void => this.journal.back() })
        .position({ right: 14, top: 8 })
    }.width('100%').height(60).constraintSize({ maxWidth: 720 })
    Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween, alignItems: ItemAlign.Center }) {
      ReviewSwitch({ labels: ['深色', '纸质'], choice: this.styleIndex, tag: 'style',
        select: (i: number): void => { if (i !== this.styleIndex) { this.styleIndex = i; this.draw() } } })
      if (this.year) {
        Row({ space: 5 }) {
          Text(this.year + ' 年').fontSize(13).lineHeight(16).fontWeight(FontWeight.Medium).fontColor(ink)
          Chevron({ tint: ink, side: 10 }).rotate({ angle: 90 })
        }.padding({ left: 14, right: 14, top: 8, bottom: 8 }).backgroundColor(surface).borderRadius(21)
          .id('pickYear').bindMenu(this.years())
      } else {
        ReviewSwitch({ labels: ['竖版', '横版'], choice: this.variant, tag: 'layout',
          select: (i: number): void => { if (i !== this.variant) { this.variant = i; this.draw() } } })
      }
    }.width('100%').constraintSize({ maxWidth: 650 }).padding({ left: 16, right: 16, top: 6, bottom: 11 })
  }

  @Builder
  actions() {
    Row({ space: 12 }) {
      SaveButton({ icon: SaveIconStyle.LINES, text: SaveDescription.SAVE_TO_GALLERY, buttonType: ButtonType.Normal })
        .fontSize(14).fontColor(ink).iconSize(18).iconColor(ink).backgroundColor(surface)
        .borderRadius(15).height(50).width('calc(50% - 6vp)').id('saveImage').enabled(!!this.preview && !this.saving)
        .onClick((event: ClickEvent, result: SaveButtonOnClickResult): void => {
          if (result === SaveButtonOnClickResult.SUCCESS) { this.save() }
          else { this.notifyUser('未获得相册保存授权') }
        })
      Button({ type: ButtonType.Normal }) {
        Row({ space: 7 }) {
          Image($r('app.media.action_share')).colorFilter(iconColor(this.getUIContext(), onAccent)).width(18).height(18)
          Text('分享图片').fontSize(15).fontWeight(FontWeight.Bold).fontColor(onAccent)
        }
      }.backgroundColor(accent).height(50).borderRadius(15).layoutWeight(1).id('sendImage')
      .enabled(!!this.preview).onClick((): void => { this.share() })
    }.width('100%').constraintSize({ maxWidth: 640 }).padding({ left: 16, right: 16, top: 12, bottom: this.journal.panelBottom + 12 })
  }

  build() {
    NavDestination() {
      FormSheet({ journal: this.journal, preview: true }) {
        Column() {
          this.header()
          Divider().color(line)
          Stack() {
            if (this.failed) {
              Button('暂时无法生成，点此重试').backgroundColor(accent).fontColor(onAccent).id('retryArt')
                .onClick((): void => this.refresh())
            } else if (this.preview && this.span > 0) {
              Scroll(this.scroll) {
                Column() {
                  Image(fileUri.getUriFromPath(this.preview.path))
                    .width(Math.min(this.variant === CardLayout.Landscape ? 720 : 460, this.span - 36))
                    .aspectRatio(1200 / this.preview.height).objectFit(ImageFit.Contain).borderRadius(16).clip(true)
                    .shadow({ radius: 12, offsetY: 6, color: '#26000000' }).id('rendered').accessibilityText(this.year ? this.year + ' 年度观影报告' : '观影票根')
                }.width('100%').padding(18)
              }.align(Alignment.Top).width('100%').height('100%').scrollBar(BarState.Off)
            } else {
              LoadingProgress().width(38).height(38).color(accent)
            }
          }.width('100%').layoutWeight(1).backgroundColor('#0A77716C')
          Divider().color(line)
          this.actions()
        }.id('preview').width('100%').height('100%').backgroundColor(paper)
        .onAreaChange((old: Area, area: Area): void => { this.span = Number(area.width) })
      }
    }.hideTitleBar(true).mode(this.journal.largeWindow ? NavDestinationMode.DIALOG : NavDestinationMode.STANDARD)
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
