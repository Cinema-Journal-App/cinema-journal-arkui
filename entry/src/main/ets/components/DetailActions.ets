import { mono, TitleMaterial } from './Design'

@ComponentV2
export struct DetailActions {
  @Require @Param positionNumber: number
  @Require @Param total: number
  @Require @Param reduced: boolean
  @Event goBack: () => void = () => {}
  @Event playFrom: () => void = () => {}
  @Event share: () => void = () => {}
  @Event edit: () => void = () => {}

  @Builder
  tool(symbolImage: Resource, label: string, tag: string, action: () => void) {
    Button({ type: ButtonType.Circle }) {
      SymbolGlyph(symbolImage).fontSize(21).fontColor([$r('sys.color.icon_primary')]).accessibilityLevel('no')
    }.width(44).height(44).backgroundColor(Color.Transparent)
    .id(tag).accessibilityText(label).onClick(action)
  }

  build() {
    Row({ space: 10 }) {
      Row() {
        this.tool($r('sys.symbol.chevron_backward'), '返回', 'back', this.goBack)
      }.width(44).height(44).borderRadius(22).attributeModifier(new TitleMaterial(this.reduced))
      Row() {
        if (this.total > 0) {
          Row() {
            Text(this.positionNumber + (this.total > 999 || this.total >= 100 && this.getUIContext().fp2px(1) > this.getUIContext().vp2px(1.1) ? '/' : ' / ') + this.total)
              .fontFamily(mono).fontColor($r('sys.color.font_primary')).maxFontScale(1.25)
              .maxLines(1).maxFontSize(12).minFontSize(8)
              .id('pageNumber').accessibilityText('第' + this.positionNumber + '页，共' + this.total + '页')
          }.padding({ left: 10, right: 10, top: 5, bottom: 5 }).borderRadius(18)
          .attributeModifier(new TitleMaterial(true)).hitTestBehavior(HitTestMode.None)
        }
      }.layoutWeight(1)
      Row() {
        this.tool($r('sys.symbol.play_square'), '从当前场次放映', 'playCurrent', this.playFrom)
        this.tool($r('sys.symbol.share'), '分享票根', 'share', this.share)
        this.tool($r('sys.symbol.pencil_line'), '编辑记录', 'edit', this.edit)
      }.borderRadius(22).attributeModifier(new TitleMaterial(this.reduced))
    }.height(60).width('100%').padding({ left: 14, right: 14 })
  }
}
