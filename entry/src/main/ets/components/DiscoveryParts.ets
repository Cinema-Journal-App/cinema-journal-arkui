import { Journal } from '../model/Journal'
import { accent, iconColor, ink, muted, RoundAction, FloatingMaterial, TitleMaterial } from './Design'

@ComponentV2
export struct ToolHeader {
  @Require @Param journal: Journal
  @Require @Param caption: string
  @Param reportYear: number = 0
  @Param layoutAction: boolean = false
  @Param menuItems: MenuElement[] = []
  @Param menuTag: string = 'venueMenu'
  @Event backStep: () => boolean = (): boolean => false

  @Param inTitleBar: boolean = false

  @Styles
  actionSurface() {
    .width(44).height(44).borderRadius(22)
    .attributeModifier(this.inTitleBar ? new TitleMaterial(this.journal.motionReduced) : new FloatingMaterial())
  }

  @Builder
  glyph(symbol: Resource) {
    SymbolGlyph(symbol).fontSize(21).fontColor([$r('sys.color.icon_primary')]).accessibilityLevel('no')
  }

  build() {
    Column() {
      Row() {
        Button({ type: ButtonType.Circle }) {
          this.glyph($r('sys.symbol.chevron_backward'))
        }.actionSurface().id('toolBack').accessibilityText('返回')
        .onClick((): void => { if (!this.backStep()) { this.journal.back() } })
        Text(this.caption).fontSize(17).fontWeight(600).fontColor(ink).textAlign(TextAlign.Center)
          .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).padding({ left: 10, right: 10 })
        if (this.reportYear > 0) {
          Button({ type: ButtonType.Circle }) {
            this.glyph($r('sys.symbol.share'))
          }.actionSurface().id('annual').accessibilityText('年度报告')
          .onClick((): void => this.journal.share('', this.reportYear))
        } else if (this.layoutAction) {
          Button({ type: ButtonType.Circle }) {
            this.glyph(this.journal.tickets ? $r('sys.symbol.square_grid_2x2') : $r('sys.symbol.rectangle_grid_1x2'))
          }.actionSurface().id('resultLayout').accessibilityText(this.journal.tickets ? '切换为海报墙' : '切换为票根卡片')
          .onClick((): void => this.journal.toggleLayout())
        } else if (this.menuItems.length > 0) {
          Button({ type: ButtonType.Circle }) {
            this.glyph(this.menuTag === 'venueMenu' ? $r('sys.symbol.sort') : $r('sys.symbol.ellipsis_circle'))
          }.actionSurface().bindMenu(this.menuItems)
          .accessibilityText(this.menuTag === 'venueMenu' ? '排序与搜索' : '更多').id(this.menuTag)
        } else {
          Row().width(44)
        }
      }.width('100%').padding({ left: 14, right: 14 }).height(60)
    }.width('100%').padding(this.inTitleBar ? this.journal.insets.topAndSides : 0)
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
    .borderRadius(24).attributeModifier(new FloatingMaterial())
  }

  build() {
    Row({ space: 8 }) {
      this.inputBar()
      if (this.collapsible && this.typing) {
        RoundAction({ symbolImage: $r('sys.symbol.xmark'), labelText: '收起键盘',
          diameter: 44, glyphSize: 20,
          act: (): void => this.getUIContext().getFocusController().clearFocus() }).id('endSearch')
      }
    }.width('100%').height(54).padding({ left: 16, right: 16, top: 4, bottom: 4 })
  }
}
