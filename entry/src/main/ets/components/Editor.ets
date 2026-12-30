import { FormSheet } from './PanelParts'
import { common } from '@kit.AbilityKit'
import { TicketForm } from '../model/TicketForm'
import { FieldMark, TicketScanner } from './TicketScanner'
import { TicketZoom } from './TicketImage'
import { Draft, DraftField, Film, localDay, Movie, Cinema } from '../model/Library'
import { Journal } from '../model/Journal'
import { accent, BarAction, ink, line, muted, paper, surface, themeColor } from './Design'

@Styles
function formCard() {
  .width('100%').padding({ left: 19, right: 19 }).borderRadius(24).backgroundColor(surface)
}

@ComponentV2
struct FormEntry {
  @Require @Param keyName: string
  @Require @Param fieldText: string
  @Require @Param prompt: string
  @Param caption: string = ''
  @Param nextField: string = ''
  @Param markText: string = ''
  @Param suggestions: string[] = []
  @Param fixedChoices: boolean = false
  @Param multiline: boolean = false
  @Event changeText: (text: string) => void = () => {}

  @Computed
  get choices(): string[] {
    if (this.fixedChoices) { return this.suggestions }
    const query = this.fieldText.trim().toLowerCase()
    if (query && this.suggestions.includes(this.fieldText.trim())) { return [] }
    return this.suggestions.filter((s: string): boolean => s.toLowerCase().includes(query)).slice(0, 8)
  }

  private optionLabel(choice: string): string {
    switch (choice) {
      case 'IMAX Xenon': return 'IMAX 氙灯'
      case 'IMAX COLA': return 'IMAX 商业激光'
      case 'IMAX XT': return 'IMAX XT 激光'
      case 'IMAX GT': return 'IMAX GT 激光'
      default: return choice
    }
  }

  private selected(choice: string): boolean {
    return this.fixedChoices && (choice === this.fieldText.trim() || (choice === '普通厅' && !this.fieldText.trim()))
  }

  build() {
    Column() {
      Row() {
        if (this.caption) {
          Text(this.caption).fontColor(muted).fontSize(16).width(68)
        }
        if (this.multiline) {
          TextArea({ text: this.fieldText, placeholder: this.prompt }).id(this.keyName)
            .layoutWeight(1).fontSize(16).fontColor(ink)
            .placeholderColor(0xB3000000 + (themeColor(this.getUIContext(), muted) & 0xFFFFFF)).minLines(1)
            .backgroundColor(Color.Transparent).padding({ top: 12, bottom: 12 })
            .onChange((text: string): void => this.changeText(text))
        } else {
          TextInput({ text: this.fieldText, placeholder: this.prompt }).id(this.keyName)
            .layoutWeight(1).fontSize(this.keyName === 'title' ? 20 : 16).fontColor(ink)
            .fontWeight(this.keyName === 'title' ? FontWeight.Bold : FontWeight.Normal)
            .type(this.keyName === 'price' ? InputType.NUMBER_DECIMAL : InputType.Normal)
            .height(52).placeholderColor(0xB3000000 + (themeColor(this.getUIContext(), muted) & 0xFFFFFF))
            .backgroundColor(Color.Transparent).padding(0).enterKeyType(EnterKeyType.Next)
            .onSubmit((key: EnterKeyType, event: SubmitEvent): void => {
              event.keepEditableState()
              this.getUIContext().getFocusController().requestFocus(this.nextField)
            })
            .onChange((text: string): void => this.changeText(text))
        }
        FieldMark({ keyName: this.keyName, markText: this.markText })
      }.width('100%').constraintSize({ minHeight: 52 })
      if (this.choices.length > 0) {
        Scroll() {
          Row({ space: 7 }) {
            ForEach(this.choices, (choice: string) => {
              Text(this.optionLabel(choice)).fontSize($r('app.float.filterChip')).fontColor(this.selected(choice) ? accent : ink)
                .padding({ left: 11, right: 11, top: 6, bottom: 6 }).borderRadius(20)
                .backgroundColor(this.selected(choice) ? 0x21000000 + (themeColor(this.getUIContext(), accent) & 0xFFFFFF) :
                  0x10000000 + (themeColor(this.getUIContext(), ink) & 0xFFFFFF))
                .accessibilityText(this.optionLabel(choice) + (this.selected(choice) ? '，已选' : ''))
                .onClick((): void => this.changeText(choice === '普通厅' && this.keyName === 'special' ? '' : choice))
            }, (s: string): string => s)
          }
        }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
        .width('100%').align(Alignment.Start).padding({ left: 68, bottom: 12 })
      }
    }.width('100%')
  }
}

@ComponentV2
struct DateFields {
  @Require @Param draft: Draft
  @Require @Param markText: string
  private day: number = 1

  aboutToAppear(): void {
    this.day = Number(this.draft.date.split('.')[2]) || 1
  }

  private toggle(unknown: boolean): void {
    if (unknown) { this.day = Number(this.draft.date.split('.')[2]) || 1 }
    this.draft.date = this.draft.date.slice(0, 8) + (unknown ? '?' : String(this.day).padStart(2, '0'))
  }

  private choose(): void {
    const parts = this.draft.date.split('.')
    const unknown = this.draft.date.endsWith('?')
    this.getUIContext().showDatePickerDialog({
      selected: new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]) || this.day),
      start: new Date(1900, 0, 1), end: new Date(2100, 11, 31),
      onDateAccept: (picked: Date): void => {
        this.day = picked.getDate()
        this.draft.date = unknown ? localDay(picked).slice(0, 8) + '?' : localDay(picked)
      }
    })
  }

  private label(): string {
    const parts = this.draft.date.split('.')
    return parts[0] + '年' + Number(parts[1]) + '月' + (parts[2] === '?' ? '' : Number(parts[2]) + '日')
  }

  build() {
    Column() {
      Row() {
        Text('日期').fontColor(ink).fontSize(16)
        FieldMark({ keyName: 'date', markText: this.markText })
        Blank()
        Text(this.label()).fontSize(16).fontColor(ink)
          .backgroundColor(0x10000000 + (themeColor(this.getUIContext(), ink) & 0xFFFFFF)).borderRadius(20)
          .padding({ left: 12, right: 12, top: 6, bottom: 6 }).id('date').onClick((): void => this.choose())
      }.width('100%').height(55)
      Divider().color(line)
      Row() {
        Text('只记得是哪个月').fontSize(16).fontColor(ink)
        Blank()
        Toggle({ type: ToggleType.Switch, isOn: this.draft.date.endsWith('?') })
          .selectedColor(accent).id('monthOnly').onChange((checked: boolean): void => this.toggle(checked))
      }.width('100%').height(50)
    }.alignItems(HorizontalAlign.Start).width('100%')
  }
}

@ComponentV2
export struct Editor {
  @Require @Param journal: Journal
  @Local form: TicketForm = new TicketForm()
  @Local wide: boolean = false
  @Local lastAdded: string = ''
  @Local lastCompleted: boolean = false
  @Local removedElsewhere: boolean = false
  private scroller: Scroller = new Scroller()
  private newField: string = ''
  private cinemas: string[] = []

  aboutToAppear(): void {
    const film: Film | undefined = this.journal.editing
    if (film) { this.form.open(film, this.host.filesDir) }
    this.cinemas = Array.from(new Set<string>(this.journal.library.cinemas.map((c: Cinema): string => c.name)))
  }

  aboutToDisappear(): void {
    if (this.form.progress) { this.form.cancel() }
    this.journal.nextTicket()
  }

  private get host(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext
  }

  private pick(action: string): void {
    this.getUIContext().getFocusController().clearFocus()
    this.scroller.scrollEdge(Edge.Top)
    this.form.start(action, this.host, this.journal, this.journal.sharedFile)
  }

  @Computed
  get locked(): boolean {
    return this.journal.busy || this.form.saving || !!this.form.pending
  }

  @Computed
  get canSave(): boolean {
    return !this.locked && !this.form.progress && this.form.draft.title.trim().length > 0 &&
      !this.form.draft.customFields.some((field: DraftField): boolean => field.incomplete)
  }

  @Computed
  get fieldNames(): string[] {
    const used = this.form.draft.customFields.map((field: DraftField): string => field.name.trim())
    const names = (this.journal.library.customFieldNames ?? []).concat(['同行人', '票类', '购票平台', '电影节'])
    return Array.from(new Set<string>(names)).filter((name: string): boolean => !used.includes(name)).slice(0, 8)
  }

  private focusField(key: string): void {
    try { this.getUIContext().getFocusController().requestFocus(key) }
    catch { console.warn('自定义栏暂时无法接收键盘输入') }
  }

  private addField(name: string): void {
    const rows = this.form.draft.customFields
    if (name) {
      for (let i = rows.length - 1; i >= 0; i--) {
        if (rows[i].name.trim().length === 0) {
          rows[i].name = name
          this.focusField('customValue-' + rows[i].id)
          return
        }
      }
    }
    const field = new DraftField(name)
    this.newField = (name ? 'customValue-' : 'customName-') + field.id
    rows.push(field)
  }

  @Monitor('journal.library')
  checkSelection(): void {
    if (this.form.editingId && !this.journal.byId.has(this.form.editingId)) {
      this.form.editingId = ''
      this.form.before = undefined
      this.removedElsewhere = true
    }
  }

  private confirmDuplicate(movie: Movie, keep: boolean): void {
    this.getUIContext().showAlertDialog({
      title: '同一天看过这部电影',
      message: '已有《' + movie.title + '》在 ' + movie.date + '（' + (movie.cinema || '未填写影院') +
        '）的记录。如果是同一天又看了一场，可以继续添加。',
      primaryButton: { value: '返回修改', action: (): void => {} },
      secondaryButton: { value: '仍要添加', action: (): void => this.save(keep, true) }
    })
  }

  private save(keep: boolean, confirmed: boolean = false): void {
    if (!this.canSave) { return }
    if (this.form.before && this.journal.byId.get(this.form.editingId)?.record.updatedAt !==
      this.form.review?.completion?.original.updatedAt) {
      this.journal.problem = '原记录已更改，请重新识别后补全。'
      return
    }
    this.getUIContext().getFocusController().clearFocus()
    this.journal.save(this.form.draft, this.form.editingId, confirmed,
      (duplicate: Movie): void => this.confirmDuplicate(duplicate, keep),
      (saved: Movie): void => { this.finish(saved, keep) })
  }

  private async finish(saved: Movie, keep: boolean, skip: boolean = false): Promise<void> {
    if (!await this.form.finish(saved, this.host.filesDir, this.journal, skip)) {
      this.getUIContext().showAlertDialog({
        title: '记录已保存', autoCancel: false,
        message: '票根原图未能更新。可以只重试原图，或跳过并保留原来的留档状态。',
        primaryButton: { value: '跳过', action: (): void => { this.finish(saved, keep, true) } },
        secondaryButton: { value: '重试原图', action: (): void => { this.finish(saved, keep) } }
      })
      return
    }
    if (keep && !this.journal.waiting) {
      this.lastAdded = saved.title
      this.lastCompleted = !!this.form.before
      this.form = new TicketForm()
      this.cinemas = Array.from(new Set<string>(this.journal.library.cinemas.map((c: Cinema): string => c.name)))
      this.removedElsewhere = false
      this.scroller.scrollEdge(Edge.Top)
    } else {
      this.journal.back()
    }
  }

  private currencies(): MenuElement[] {
    const currencies = this.journal.options.currencies
    return this.journal.options.currencyNames.map((name: string, i: number): MenuElement => {
      return { value: name, action: (): void => { this.form.draft.currency = currencies[i] } }
    })
  }

  @Builder
  heading(caption: string) {
    Text(caption).fontSize(15).fontColor(muted).fontWeight(FontWeight.Medium)
      .margin({ top: 26, left: 20, bottom: 8 })
  }

  @Builder
  venue() {
    Column() {
      FormEntry({ keyName: 'cinema', nextField: 'hall', markText: this.form.marks['cinema'] ?? '', caption: '影院', fieldText: this.form.draft.cinema,
        prompt: '输入时会联想去过的影院', suggestions: this.cinemas,
        changeText: (text: string): void => {
          const draft = this.form.draft
          const regions = this.journal.library.regionByCinema
          if (!draft.region || (!this.form.editingId && draft.region === regions[draft.cinema.trim()])) {
            draft.region = regions[text.trim()] ?? ''
          }
          draft.cinema = text
        } })
      Divider().color(line)
      FormEntry({ keyName: 'hall', nextField: 'seat', markText: this.form.marks['hall'] ?? '', caption: '影厅', fieldText: this.form.draft.hall,
        prompt: '杜比视界·全景声厅', suggestions: this.journal.byCinema.get(this.form.draft.region.trim() + '\n' + this.form.draft.cinema.trim())?.halls ?? [],
        changeText: (text: string): void => { this.form.draft.hall = text } })
      Divider().color(line)
      FormEntry({ keyName: 'seat', nextField: 'region', markText: this.form.marks['seat'] ?? '', caption: '座位', fieldText: this.form.draft.seat, prompt: '5排13座',
        changeText: (text: string): void => { this.form.draft.seat = text } })
      Divider().color(line)
      FormEntry({ keyName: 'region', nextField: 'price', markText: this.form.marks['region'] ?? '', caption: '地区', fieldText: this.form.draft.region, prompt: '去过的影院会自动带出',
        suggestions: this.journal.library.regions, changeText: (text: string): void => { this.form.draft.region = text } })
    }.formCard()
  }

  @Builder
  formats() {
    Column() {
      FormEntry({ keyName: 'special', nextField: 'format', markText: this.form.marks['special'] ?? '', caption: '特效厅', fieldText: this.form.draft.special, prompt: '普通厅留空',
        suggestions: ['普通厅'].concat(this.journal.options.specialHalls), fixedChoices: true,
        changeText: (text: string): void => { this.form.draft.special = text } })
      Divider().color(line)
      FormEntry({ keyName: 'format', nextField: 'price', markText: this.form.marks['format'] ?? '', caption: '制式', fieldText: this.form.draft.format, prompt: '选择或手动输入',
        suggestions: this.journal.options.formats, fixedChoices: true,
        changeText: (text: string): void => { this.form.draft.format = text } })
    }.formCard()
    Text('特效厅填影厅类型，制式填放映拷贝的版本。普通拷贝可填 2D。')
      .fontColor(muted).fontSize(12).lineHeight(18).padding({ left: 14, right: 14, top: 9 })
  }

  @Builder
  priceNote() {
    Column() {
      Row() {
        FormEntry({ keyName: 'price', nextField: 'note', markText: this.form.marks['priceText'] ?? '', caption: '票价', fieldText: this.form.draft.priceText, prompt: '留空表示未知',
          changeText: (text: string): void => { this.form.draft.priceText = text } }).layoutWeight(1)
        Text(this.form.draft.currency + ' ▾').fontSize(15).fontColor(accent).padding(10)
          .bindMenu(this.currencies()).id('currency')
      }.width('100%')
      Divider().color(line)
      FormEntry({ keyName: 'note', multiline: true, markText: this.form.marks['note'] ?? '', caption: '备注', fieldText: this.form.draft.note, prompt: '点映 / 路演 / 配音版本…',
        changeText: (text: string): void => { this.form.draft.note = text } })
    }.formCard()
  }

  @Builder
  customFields() {
    Column() {
      ForEach(this.form.draft.customFields, (field: DraftField) => {
        Column() {
          Row() {
            FormEntry({ keyName: 'customName-' + field.id, nextField: 'customValue-' + field.id,
              caption: '栏名', fieldText: field.name, prompt: '如同行人',
              changeText: (text: string): void => { field.name = text } }).layoutWeight(1)
            Button({ type: ButtonType.Circle }) {
              Text('−').fontSize(21).fontColor(muted)
            }.width(36).height(36).backgroundColor(Color.Transparent).id('removeCustom-' + field.id)
            .accessibilityText('删除自定义栏 ' + field.name)
            .onClick((): void => {
              this.form.draft.customFields = this.form.draft.customFields.filter((row: DraftField): boolean => row.id !== field.id)
            })
          }.width('100%')
          FormEntry({ keyName: 'customValue-' + field.id, multiline: true, caption: '内容',
            fieldText: field.value, prompt: '填写内容', changeText: (text: string): void => { field.value = text } })
          if (field.incomplete) {
            Text('请补全栏名和内容，或删除这一栏').fontSize(12).fontColor(accent).margin({ bottom: 10 })
          }
          Divider().color(line)
        }.width('100%').alignItems(HorizontalAlign.Start).onAppear((): void => {
          if (this.newField) {
            this.focusField(this.newField)
            this.newField = ''
          }
        })
      }, (field: DraftField): string => field.id.toString())
      Text('＋ 添加自定义栏').height(48).fontSize(16).fontColor(accent).id('addCustomField')
        .accessibilityText('添加自定义栏').onClick((): void => this.addField(''))
      if (this.fieldNames.length) {
        Scroll() {
          Row({ space: 7 }) {
            ForEach(this.fieldNames, (name: string) => {
              Text(name).fontSize($r('app.float.filterChip')).fontColor(ink)
                .padding({ left: 11, right: 11, top: 6, bottom: 6 }).borderRadius(20)
                .backgroundColor(0x10000000 + (themeColor(this.getUIContext(), ink) & 0xFFFFFF))
                .onClick((): void => this.addField(name))
            }, (name: string): string => name)
          }
        }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
        .width('100%').align(Alignment.Start).padding({ bottom: 14 })
      }
    }.alignItems(HorizontalAlign.Start).formCard()
    Text('只记在这次观影里。分享票根时，可单独选择要显示的栏。')
      .fontSize(12).lineHeight(18).fontColor(muted).padding({ left: 14, right: 14, top: 9, bottom: 9 })
  }

  private runInitialAction(): void {
    const action = this.journal.initialAction
    if (action) {
      this.journal.initialAction = ''
      this.pick(action)
      this.journal.sharedFile = ''
    }
  }

  build() {
    FormSheet({ journal: this.journal, sideBySide: !!this.form.picture,
      blockBack: this.form.saving, shown: (): void => this.runInitialAction() }) {
      Column() {
        Row() {
          BarAction({ actionId: 'cancel', caption: '取消', available: !this.form.saving, act: (): void => this.journal.back() })
          Blank()
          Text(this.form.before ? '补全记录' : (this.form.editingId ? '编辑记录' : '新增记录')).fontSize(17).fontColor(ink).fontWeight(600)
          Blank()
          BarAction({ actionId: 'save', caption: this.form.editingId ? '保存' : '添加', available: this.canSave,
            act: (): void => this.save(false) })
        }.height(60).width('100%').constraintSize({ maxWidth: 720 }).padding({ left: 14, right: 14 })
        if (this.removedElsewhere) {
          Text('这场记录已在其他设备删除。草稿已保留，点「添加」可另存为新场次。').id('draftNotice')
            .constraintSize({ maxWidth: 720 }).fontColor(accent).fontSize(14).padding({ left: 20, right: 20, top: 6, bottom: 6 })
        }
        Row() {
          Scroll(this.scroller) {
            Column() {
              if (this.lastAdded) {
                Text((this.lastCompleted ? '已补全《' : '已添加《') + this.lastAdded + '》，接着记下一张').fontColor(accent)
                  .fontSize(14).margin({ top: 12, left: 12 })
              }
              TicketScanner({ journal: this.journal, form: this.form, pick: (action: string): void => this.pick(action) })
              Column() {
                this.heading('影片')
                Column() {
                  FormEntry({ keyName: 'title', nextField: 'cinema', markText: this.form.marks['title'] ?? '', fieldText: this.form.draft.title, prompt: '片名',
                    changeText: (text: string): void => { this.form.draft.title = text } })
                }.formCard()
                this.heading('场次')
                Column() { DateFields({ draft: this.form.draft, markText: this.form.marks['date'] ?? '' }) }.formCard()
                if (this.form.draft.date.endsWith('?') || this.form.draft.date > localDay()) {
                  Text(this.form.draft.date.endsWith('?') ? '记作 ' + this.form.draft.date + '，海报墙上只显示月份' : '未来的场次会标为「待看」')
                    .fontColor(muted).fontSize(13).padding({ top: 7, left: 19, right: 19 })
                }
                this.heading('影院')
                this.venue()
                this.heading('特效厅与制式')
                this.formats()
                this.heading('票价与备注')
                this.priceNote()
                this.heading('自定义栏')
                this.customFields()
                if (this.form.adding) {
                  Button('保存并记下一张').width('100%').height(48).fontColor(accent)
                    .backgroundColor(surface).border({ width: 1, color: accent }).margin({ top: 22 })
                    .enabled(this.canSave).id('saveNext')
                    .onClick((): void => this.save(true))
                }
              }.alignItems(HorizontalAlign.Start).width('100%').enabled(!this.form.progress)
            }.alignItems(HorizontalAlign.Start).width('100%').constraintSize({ maxWidth: 720 })
            .padding({ left: 16, right: 16, bottom: this.journal.panelBottom + 48 })
          }.height('100%').layoutWeight(1).align(Alignment.Top)
          if (this.wide && this.form.picture) {
            Column({ space: 10 }) {
              Text('对照票根 · 双击或捏合缩放').fontSize(13).fontColor(muted)
              Stack() {
                TicketZoom({ pixels: this.form.picture, reduced: this.journal.motionReduced })
              }.layoutWeight(1).width('100%').borderRadius(14).clip(true)
            }.layoutWeight(1).height('100%').padding({ right: 20, top: 14, bottom: 20 })
          }
        }.width('100%').layoutWeight(1).enabled(!this.form.saving)
      }.backgroundColor(paper).width('100%').height('100%')
      .onAreaChange((oldArea: Area, area: Area): void => { this.wide = Number(area.width) >= 680 })
    }
  }
}
