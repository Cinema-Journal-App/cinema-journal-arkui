import { Journal } from '../model/Journal'
import { accent, iconColor, ink, line, muted, RoundAction, surface } from './Design'

@ComponentV2
export struct ToolHeader {
  @Require @Param journal: Journal
  @Require @Param caption: string
  @Param reportYear: number = 0
  @Param layoutAction: boolean = false
  @Param menuItems: MenuElement[] = []
  @Param menuTag: string = 'venueMenu'
  @Event backStep: () => boolean = (): boolean => false

  build() {
    Row() {
      RoundAction({ symbolImage: $r('app.media.action_back'), labelText: '返回', diameter: 44, glyphSize: 22,
        act: (): void => { if (!this.backStep()) { this.journal.back() } } }).id('toolBack')
      Text(this.caption).fontSize(17).fontWeight(600).fontColor(ink).textAlign(TextAlign.Center)
        .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).padding({ left: 10, right: 10 })
      if (this.reportYear > 0) {
        Image($r('app.media.action_share')).width(44).height(44).padding(11)
          .objectFit(ImageFit.Contain).colorFilter(iconColor(this.getUIContext(), ink))
          .backgroundColor(surface).borderRadius(22).border({ color: line, width: 0.8 })
          .id('annual').accessibilityText('年度报告').onClick((): void => this.journal.share('', this.reportYear))
      } else if (this.layoutAction) {
        Image(this.journal.tickets ? $r('app.media.grid') : $r('app.media.ticket'))
          .width(44).height(44).padding(11).objectFit(ImageFit.Contain).colorFilter(iconColor(this.getUIContext(), ink))
          .backgroundColor(surface).borderRadius(22).border({ color: line, width: 0.8 }).id('resultLayout')
          .accessibilityText(this.journal.tickets ? '切换为海报墙' : '切换为票根卡片')
          .onClick((): void => this.journal.toggleLayout())
      } else if (this.menuItems.length > 0) {
        Image(this.menuTag === 'venueMenu' ? $r('app.media.action_sort') : $r('app.media.more')).width(44).height(44).padding(11)
          .colorFilter(iconColor(this.getUIContext(), ink)).objectFit(ImageFit.Contain)
          .backgroundColor(surface).borderRadius(22).border({ color: line, width: 0.8 })
          .bindMenu(this.menuItems).accessibilityText(this.menuTag === 'venueMenu' ? '排序与搜索' : '更多').id(this.menuTag)
      } else {
        Row().width(44)
      }
    }.width('100%').padding({ left: 14, right: 14 }).height(60)
  }
}

@ComponentV2
export struct QueryField {
  @Require @Param currentText: string
  @Require @Param prompt: string
  @Require @Param keyName: string
  @Param submitButton: boolean = false
  @Param editing: boolean = false
  @Event update: (s: string) => void = () => {}
  @Event submit: () => void = () => {}
  @Param collapsible: boolean = false
  @Local typing: boolean = false
  @Event focusChanged: (value: boolean) => void = () => {}

  private editFocus(value: boolean): void {
    this.typing = value
    this.focusChanged(value)
  }

  private search(): void {
    this.getUIContext().getFocusController().clearFocus()
    this.submit()
  }

  @Builder
  inputBar() {
    Row({ space: 7 }) {
      Image(this.editing ? $r('sys.media.ohos_ic_public_edit') : $r('app.media.search')).width(20).height(20).colorFilter(iconColor(this.getUIContext(), ink))
      TextInput({ text: this.currentText, placeholder: this.prompt }).id(this.keyName)
        .backgroundColor(Color.Transparent).height(44).padding({ left: 2, right: 2 }).fontSize(16).fontColor(ink)
        .placeholderColor(muted).placeholderFont({ size: 15 }).caretColor(accent).layoutWeight(1)
        .enterKeyType(this.editing ? EnterKeyType.Done : EnterKeyType.Search).onChange((s: string): void => this.update(s))
        .onFocus((): void => this.editFocus(true)).onBlur((): void => this.editFocus(false))
        .onSubmit((): void => this.search())
      if (this.currentText.length > 0) {
        Image($r('sys.media.ohos_ic_public_close')).width(40).height(40).padding(10)
          .colorFilter(iconColor(this.getUIContext(), muted)).id('clearQuery').accessibilityText('清空输入')
          .onClick((): void => {
            this.update('')
            this.getUIContext().getFocusController().requestFocus(this.keyName)
          })
      }
      if (this.submitButton) {
        Button('搜索').fontSize(15).padding({ left: 6, right: 12 }).height(40).enabled(!!this.currentText.trim())
          .fontColor(accent).backgroundColor(Color.Transparent).id('submitQuery').onClick((): void => this.search())
      }
    }.layoutWeight(1).height(46).padding({ left: 14, right: 4 })
    .borderRadius(24).backgroundColor(surface).border({ width: 0.8, color: line })
    .shadow({ radius: 7, offsetY: 2, color: '#13000000' })
  }

  build() {
    Row({ space: 8 }) {
      this.inputBar()
      if (this.collapsible && this.typing) {
        RoundAction({ symbolImage: $r('sys.media.ohos_ic_public_close'), labelText: '收起键盘',
          diameter: 44, glyphSize: 20,
          act: (): void => this.getUIContext().getFocusController().clearFocus() }).id('endSearch')
      }
    }.width('100%').height(54).padding({ left: 16, right: 16, top: 4, bottom: 4 })
  }
}
