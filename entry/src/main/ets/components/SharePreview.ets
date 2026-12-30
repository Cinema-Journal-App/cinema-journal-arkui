import { FormSheet } from './PanelParts'
import { common } from '@kit.AbilityKit'
import { fileUri } from '@kit.CoreFileKit'
import { Journal } from '../model/Journal'
import { RecordCustomField, YearBlock } from '../model/Library'
import { CardLayout, ReportArt, ShareImage } from '../model/ShareArt'
import { artwork, renderPng, savePng, sendPng } from '../model/Share'
import { ReviewSwitch } from './StatsCharts'
import { accent, BarAction, Chevron, iconColor, ink, isDark, line, muted, onAccent, paper, surface } from './Design'

@ComponentV2
export struct SharePreview {
  @Require @Param journal: Journal
  @Local year: number = 0
  @Local showYears: boolean = false
  @Local styleIndex: number = 0
  @Local variant: CardLayout = CardLayout.Portrait
  @Local shared: number[] = []
  @Local preview?: ShareImage
  @Local private shown?: ShareImage
  @Local failed: boolean = false
  @Local span: number = 0
  @Local saving: boolean = false
  private request: number = 0
  private photos?: ReportArt
  private host: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext
  private scroll: Scroller = new Scroller()

  aboutToAppear(): void {
    this.year = this.journal.shareYear
    this.variant = this.year ? CardLayout.Annual : CardLayout.Portrait
    this.styleIndex = isDark(this.getUIContext()) ? 0 : 1
    this.refresh()
  }

  aboutToDisappear(): void { this.request++ }

  @Computed
  get ready(): boolean { return !!this.preview && this.preview.path === this.shown?.path }

  @Computed
  get customFields(): RecordCustomField[] {
    return this.year ? [] : this.journal.byId.get(this.journal.shareID)?.record.customFields ?? []
  }

  // 新图在旧图下方解码。两张图各用自己的宽高比，交接时保留滚动容器。
  @Computed
  get layers(): ShareImage[] {
    const files: ShareImage[] = []
    if (this.preview && !this.ready) { files.push(this.preview) }
    if (this.shown) { files.push(this.shown) }
    return files
  }

  @Monitor('journal.library')
  refresh(): void {
    if (this.shared.length) {
      this.shared = []
      this.shown = undefined
    }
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
      const fields = this.customFields.filter((field: RecordCustomField, i: number): boolean => this.shared.includes(i))
      const file = await renderPng(this.host, this.photos, this.variant, this.styleIndex === 0, fields)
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
    if (!this.ready || !this.preview || this.saving) { return }
    this.saving = true
    try {
      await savePng(this.host, this.preview)
      this.notifyUser('已保存到相册')
    } catch (error) {
      this.notifyUser((error as Error).message)
    } finally { this.saving = false }
  }

  private async share(): Promise<void> {
    if (!this.ready || !this.preview) { return }
    try { await sendPng(this.host, this.preview, this.year ? this.year + ' 年度观影报告' : '影见 · 观影票根') }
    catch (error) { this.notifyUser((error as Error).message) }
  }

  private fieldMenu(): MenuElement[] {
    return this.customFields.map((field: RecordCustomField, i: number): MenuElement => {
      const selected = this.shared.includes(i)
      return {
        value: (selected ? '✓ ' : '') + field.name + ' · ' + field.value.replace(/\n/g, ' '),
        action: (): void => {
          this.shared = selected ? this.shared.filter((n: number): boolean => n !== i) : this.shared.concat([i])
          this.shown = undefined
          this.draw()
        }
      }
    })
  }

  private years(): MenuElement[] {
    return this.journal.library.sections.map((s: YearBlock): MenuElement => {
      return { value: s.year + ' 年', action: (): void => {
        this.showYears = false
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
      ReviewSwitch({ labels: ['深色', '纸质'], choice: this.styleIndex, tag: 'style', reduced: this.journal.motionReduced,
        select: (i: number): void => { if (i !== this.styleIndex) { this.styleIndex = i; this.draw() } } })
      if (this.year) {
        Button({ type: ButtonType.Capsule }) {
          Row({ space: 5 }) {
            Text(this.year + ' 年').fontSize(13).lineHeight(16).fontWeight(FontWeight.Medium).fontColor(ink)
            Chevron({ tint: ink, side: 10 }).rotate({ angle: 90 })
          }.padding({ left: 14, right: 14, top: 8, bottom: 8 })
        }.padding(0).backgroundColor(surface).accessibilityText('选择年份，' + this.year + ' 年')
        .id('pickYear').onClick((): void => { this.showYears = true })
        .bindMenu(this.showYears, this.years(), { onDisappear: (): void => { this.showYears = false } })
      } else {
        ReviewSwitch({ labels: ['竖版', '横版'], choice: this.variant, tag: 'layout', reduced: this.journal.motionReduced,
          select: (i: number): void => { if (i !== this.variant) { this.variant = i; this.draw() } } })
      }
    }.width('100%').constraintSize({ maxWidth: 650 }).padding({ left: 16, right: 16, top: 6, bottom: 11 })
    if (this.customFields.length > 0) {
      Row({ space: 8 }) {
        Text('显示自定义栏').fontColor(ink).fontSize(14).layoutWeight(1)
        Text(this.shared.length ? '已选 ' + this.shared.length + ' 项' : '全部隐藏').fontSize(14).fontColor(muted)
        Chevron({ tint: muted, side: 10 }).rotate({ angle: 90 })
      }.width('100%').constraintSize({ maxWidth: 650 }).height(46).padding({ left: 20, right: 20 })
      .id('shareFields').bindMenu(this.fieldMenu())
    }
  }

  @Builder
  actions() {
    Row({ space: 12 }) {
      SaveButton({ icon: SaveIconStyle.LINES, text: SaveDescription.SAVE_TO_GALLERY, buttonType: ButtonType.Normal })
        .fontSize(14).fontColor(ink).iconSize(18).iconColor(ink).backgroundColor(surface)
        .borderRadius(15).height(50).width('calc(50% - 6vp)').id('saveImage').enabled(this.ready && !this.saving)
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
      .enabled(this.ready).onClick((): void => { this.share() })
    }.width('100%').constraintSize({ maxWidth: 640 }).padding({ left: 16, right: 16, top: 12, bottom: this.journal.panelBottom + 12 })
  }

  build() {
    FormSheet({ journal: this.journal, preview: true }) {
      Column() {
        this.header()
        Divider().color(line)
        Stack() {
          if (this.failed) {
            Button('暂时无法生成，点此重试').backgroundColor(accent).fontColor(onAccent).id('retryArt')
              .onClick((): void => this.refresh())
          } else if (this.layers.length && this.span > 0) {
            Scroll(this.scroll) {
              Stack({ alignContent: Alignment.Top }) {
                ForEach(this.layers, (file: ShareImage) => {
                  Image(fileUri.getUriFromPath(file.path))
                    .width(Math.min(file.variant === CardLayout.Landscape ? 720 : 460, this.span - 36))
                    .aspectRatio(1200 / file.height).objectFit(ImageFit.Contain).borderRadius(16).clip(true)
                    .shadow({ radius: 12, offsetY: 6, color: '#26000000' })
                    .transition(TransitionEffect.asymmetric(TransitionEffect.IDENTITY,
                      TransitionEffect.OPACITY.animation({ duration: this.journal.motionReduced ? 0 : 160, curve: Curve.EaseOut })))
                    .id(this.shown?.path === file.path ? (this.ready ? 'rendered' : 'updatingPreview') : '')
                    .onComplete((e): void => {
                      if (e?.loadingStatus === 1 && this.preview?.path === file.path) { this.shown = file }
                    })
                    .onError((): void => { if (this.preview?.path === file.path) { this.failed = true } })
                }, (file: ShareImage): string => file.path)
              }.width('100%').padding(18)
              .accessibilityGroup(true)
              .accessibilityText(!this.ready ? '正在更新预览' : this.year ? this.year + ' 年度观影报告' : '观影票根')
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
  }
}
