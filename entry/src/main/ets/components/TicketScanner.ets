import { FilmProvider } from '../model/Accounts'
import { Journal } from '../model/Journal'
import { fieldList, TicketForm } from '../model/TicketForm'
import { TicketViewer } from './TicketImage'
import { accent, Chevron, iconColor, ink, line, muted, paper, surface, themeColor } from './Design'

@ComponentV2
export struct FieldMark {
  @Require @Param markText: string
  @Require @Param keyName: string
  build() {
    Row() {
      if (this.markText) {
        Text(this.markText).fontSize(12).fontWeight(FontWeight.Bold).fontColor(accent).textAlign(TextAlign.Center)
          .backgroundColor(paper).borderRadius(10).width(19).height(19).margin({ left: 5 })
          .accessibilityText(this.markText === '?' ? '待核对' : '自动填写').id('mark-' + this.keyName)
      }
    }
  }
}

@ComponentV2
struct ReviewNote {
  @Require @Param caption: string
  @Param buttonName: string = ''
  @Param noteId: string = ''
  @Event tap: () => void = () => {}
  build() {
    Row() {
      Text(this.caption).layoutWeight(1).fontSize(13).lineHeight(19).fontColor(ink)
      if (this.buttonName) {
        Button(this.buttonName).height(40).fontSize(13).fontColor(accent).id(this.noteId)
          .backgroundColor(Color.Transparent).onClick((): void => this.tap())
      }
    }.width('100%').margin({ top: 8 })
  }
}

@ComponentV2
export struct TicketScanner {
  @Require @Param journal: Journal
  @Require @Param form: TicketForm
  @Local showing: boolean = false
  @Event pick: (action: string) => void = () => {}

  @Computed
  get engineBadge(): string {
    if (this.journal.settings.visionMode !== 'cloud') { return '本机识别' }
    return this.journal.options.providers.find((p: FilmProvider): boolean =>
      p.id === this.journal.settings.visionProvider)?.shortName ?? '云端 AI'
  }

  @Computed
  get headline(): string {
    if (this.form.progress) { return this.form.progress }
    if (!this.form.adding) {
      if (this.form.replaced) { return '已选择新原图' }
      return this.form.picture ? '已留档票根原图' : '票根原图'
    }
    if (this.form.review) { return this.form.review.source === 'cloud' ? 'AI 识别完成' : '本机识别完成' }
    return this.form.engine ? '没认出来' : '识票自动填写'
  }

  @Computed
  get matchHint(): string {
    const match = this.form.review?.completion
    if (!match) { return '' }
    if (this.form.before) { return '正在补全《' + match.original.title + '》，仅填入原有记录的空项。' }
    const missing = fieldList(Object.keys(match.fields))
    if (!missing) { return '这场已经记过。同日又看了一场可继续添加。' }
    return '记过 ' + match.original.date + ' 的《' + match.original.title + '》，可补' + missing + '。'
  }

  @Computed
  get cinemaHint(): string {
    const note = this.form.review?.cinemaNote
    if (!note || !this.form.marks['cinema']) { return '' }
    if (note.kind === 'suggestion') { return '是不是你去过的「' + note.name + '」？' }
    return (note.kind === 'remembered' ? '按上次的改法填写影院' : '已采用历史影院名称') + '，票上是「' + note.name + '」。'
  }

  @Computed
  get doubtful(): string {
    const marks = this.form.marks
    return fieldList(Object.keys(marks).filter((k: string): boolean => marks[k] === '?'))
  }

  private useName(): void {
    const name = this.form.review?.cinemaNote?.name
    if (name) {
      this.form.draft.cinema = name
      if (!this.form.draft.region) { this.form.draft.region = this.journal.library.regionByCinema[name] ?? '' }
    }
  }

  @Builder
  viewer() {
    if (this.form.picture) {
      TicketViewer({ pixels: this.form.picture, reduced: this.journal.motionReduced,
        dismissPhoto: (): void => { this.showing = false } })
    }
  }

  @Builder
  addOriginal() {
    Text('票根原图').fontColor(muted).fontWeight(FontWeight.Medium).fontSize(15)
      .margin({ top: 16, left: 20, bottom: 8 }).id('originalTitle')
    Row({ space: 10 }) {
      Image($r('app.media.action_album')).width(21).height(21).colorFilter(iconColor(this.getUIContext(), accent))
      Text(this.form.removed ? '已标记移除，点此重新添加' : '添加票根原图').fontSize(16).fontColor(accent).layoutWeight(1)
    }.width('100%').constraintSize({ minHeight: 52 }).padding({ left: 20, right: 20, top: 10, bottom: 10 })
    .backgroundColor(surface).borderRadius(24).id('scan-album').onClick((): void => this.pick('album'))
    Text('保存后生效。原图仅存本机，不随同步或备份导出。').fontSize(12).lineHeight(17).fontColor(muted)
      .padding({ left: 20, right: 16, top: 7 })
    if (this.form.notice) {
      Text(this.form.notice).fontSize(13).lineHeight(19).fontColor(accent).margin({ top: 8 }).id('originalNotice')
    }
  }

  @Builder
  introduction() {
    Row({ space: 12 }) {
      Image($r('app.media.action_scan')).width(44).height(44).padding(8).objectFit(ImageFit.Contain)
        .colorFilter(iconColor(this.getUIContext(), accent))
      Column({ space: 3 }) {
        Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
          Text('识票自动填写').fontColor(ink).fontSize(15).fontWeight(FontWeight.Bold).id('scanIntro')
            .margin({ right: 6 })
          Row() {
            Text(this.engineBadge).fontColor(accent).fontSize(11).fontWeight(FontWeight.Medium)
            Chevron({ tint: accent, side: 9 })
          }.padding({ left: 6, right: 6, top: 3, bottom: 3 }).borderRadius(14)
          .backgroundColor(0x1A000000 + (themeColor(this.getUIContext(), accent) & 0xFFFFFF))
        }
        Text('支持淘票票、猫眼截图和纸质票').fontSize(12).lineHeight(17).fontColor(muted)
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      .onClick((): void => this.journal.panel('vision')).id('scanIntroSettings')
    }.width('100%')
  }

  @Builder
  top() {
    Row({ space: 12 }) {
      if (this.form.picture) {
        Image(this.form.picture).width(52).height(66).borderRadius(8).objectFit(ImageFit.Cover)
          .border({ width: 1, color: line }).onClick((): void => { this.showing = true }).accessibilityText('查看票根原图')
          .id('original').bindContentCover($$this.showing, this.viewer, { enableSafeArea: true, backgroundColor: '#121110',
            modalTransition: this.journal.motionReduced ? ModalTransition.NONE : ModalTransition.DEFAULT })
      } else {
        Image(this.form.adding ? $r('app.media.action_scan') : $r('app.media.action_album'))
          .width(52).height(66).objectFit(ImageFit.Contain).padding(13)
          .colorFilter(iconColor(this.getUIContext(), accent)).backgroundColor(paper).borderRadius(8)
      }
      Column({ space: 5 }) {
        Text(this.headline).fontColor(ink).fontSize(15).fontWeight(FontWeight.Bold).id('scanTitle')
        if (this.form.progress) {
          LoadingProgress().width(23).height(23).color(accent)
        } else if (this.form.adding) {
          Text(this.engineBadge + '  ›').fontColor(accent).fontSize(12).fontWeight(FontWeight.Medium)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 }).backgroundColor(paper).borderRadius(18)
            .onClick((): void => this.journal.panel('vision')).id('scanSettings')
        } else {
          Text(this.form.removed ? '已标记移除，保存后生效' : '保存后生效，仅在本机留档').fontSize(12).fontColor(muted)
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      if (this.form.progress) {
        Button('取消').fontSize(14).fontColor(accent).backgroundColor(Color.Transparent)
          .id('cancelScan').onClick((): void => this.form.cancel())
      } else if (this.form.adding && this.form.picture) {
        Button('重识').fontSize(14).fontColor(accent).backgroundColor(Color.Transparent)
          .id('rescan').onClick((): void => this.pick('rescan'))
      }
    }.width('100%')
  }

  @Builder
  action(caption: string, glyph: Resource, keyName: string) {
    Row({ space: 5 }) {
      Image(glyph).width(17).height(17).colorFilter(iconColor(this.getUIContext(), accent))
      Text(caption).fontSize(14).fontWeight(FontWeight.Medium).fontColor(accent)
    }.layoutWeight(1).constraintSize({ minHeight: 42 }).justifyContent(FlexAlign.Center)
    .backgroundColor(0x1A000000 + (themeColor(this.getUIContext(), accent) & 0xFFFFFF)).borderRadius(11)
    .border({ width: 0.8, color: 0x3D000000 + (themeColor(this.getUIContext(), accent) & 0xFFFFFF) }).id('scan-' + keyName).onClick((): void => this.pick(keyName))
  }

  @Builder
  actions() {
    Row({ space: 8 }) {
      this.action(this.form.adding ? '相册' : (this.form.picture ? '更换' : '添加票根原图'), $r('app.media.action_album'), 'album')
      if (this.form.adding) {
        this.action('拍照', $r('app.media.action_camera'), 'camera')
        Stack() {
          PasteButton({ icon: PasteIconStyle.LINES, text: PasteDescription.PASTE, buttonType: ButtonType.Normal })
            .iconSize(17).fontSize(14).fontColor(accent).iconColor(accent).borderRadius(11)
            .backgroundColor(0x1A000000 + (themeColor(this.getUIContext(), accent) & 0xFFFFFF))
            .height(42).width('100%').id('scan-paste')
            .onClick((event: ClickEvent, result: PasteButtonOnClickResult): void => {
              if (result === PasteButtonOnClickResult.SUCCESS) { this.pick('paste') }
              else { this.form.notice = '无法读取剪贴板，请从相册选择。' }
            })
        }.layoutWeight(1)
      } else if (this.form.picture) {
        Button('移除').fontSize(14).fontColor($r('app.color.remove')).backgroundColor(Color.Transparent)
          .id('removePhoto').onClick((): void => this.form.remove())
      }
    }.width('100%').margin({ top: 12 })
  }

  @Builder
  archive() {
    Divider().color(line).margin({ top: 12 })
    Row() {
      Column({ space: 3 }) {
        Text('留档票根原图').fontSize(14).fontWeight(FontWeight.Medium).fontColor(ink)
        Text('只存本机，不随同步或备份导出').fontSize(12).fontColor(muted)
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Toggle({ type: ToggleType.Switch, isOn: this.form.archive }).selectedColor(accent)
        .id('archive').onChange((on: boolean): void => { this.form.archive = on })
    }.width('100%').margin({ top: 10 })
    if (this.matchHint) {
      ReviewNote({ caption: this.matchHint, noteId: this.form.before ? 'undoComplete' : 'complete',
        buttonName: this.form.before ? '改成新增' : (this.form.review?.completion && Object.keys(this.form.review.completion.fields).length ? '补全那条' : ''),
        tap: (): void => this.form.complete(this.journal) })
    } else if (this.form.review?.rewatch) {
      ReviewNote({ caption: '第 ' + (this.form.review.rewatch + 1) + ' 次看《' + this.form.review.fields['title'] + '》' })
    }
    if (this.cinemaHint) {
      ReviewNote({ caption: this.cinemaHint, buttonName: this.form.review?.cinemaNote?.kind === 'suggestion' ? '是这家' : '用票上的',
        noteId: 'cinemaChoice', tap: (): void => this.useName() })
    }
    if (this.form.review?.rememberedSpecial && this.form.marks['special']) {
      ReviewNote({ caption: '票上没写特效厅，按以前在' + this.form.draft.hall + '的记录填了「' + this.form.draft.special + '」。' })
    }
    if (this.doubtful) {
      ReviewNote({ caption: '请对照原图核对带问号的' + this.doubtful + '。', buttonName: '看原图',
        noteId: 'inspect', tap: (): void => { this.showing = true } })
    }
  }

  @Builder
  scanCard() {
    Column() {
      if (this.form.adding && !this.form.picture && !this.form.progress && !this.form.engine) {
        this.introduction()
      } else {
        this.top()
      }
      if (!this.form.progress) {
        if (this.form.notice) {
          Text(this.form.notice).fontSize(13).lineHeight(19).fontColor(accent).margin({ top: 8 }).id('scanNotice')
        }
        if (this.form.adding && this.form.engine) {
          Text(this.form.review ? this.form.engine + ' · 已填' + fieldList(Object.keys(this.form.review.fields)) :
            '换一张清晰的票，或直接手动填写。').fontSize(12).lineHeight(18).fontColor(muted).margin({ top: 8 })
        }
        this.actions()
        if (this.form.adding && this.form.picture) { this.archive() }
      }
      if (this.journal.waiting > 0) {
        Text('另有 ' + this.journal.waiting + ' 张分享图片，完成或取消后继续。')
          .fontSize(13).fontColor(accent).margin({ top: 8 }).id('waiting')
      }
    }.padding({ top: 17, bottom: 17, left: 19, right: 19 }).width('100%')
    .alignItems(HorizontalAlign.Start).margin({ top: 18 }).backgroundColor(surface).borderRadius(24)
  }

  build() {
    if (!this.form.adding && !this.form.picture && !this.form.progress) {
      this.addOriginal()
    } else {
      this.scanCard()
    }
  }
}
