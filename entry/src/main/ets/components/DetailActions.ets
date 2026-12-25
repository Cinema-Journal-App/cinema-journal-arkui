import { iconColor, ink, line, mono, surface, themeColor, TitleMaterial } from './Design'

@ComponentV2
export struct DetailActions {
  @Require @Param positionNumber: number
  @Require @Param total: number
  @Require @Param reduced: boolean
  @Event goBack: () => void = () => {}
  @Event playFrom: () => void = () => {}
  @Event share: () => void = () => {}
  @Event edit: () => void = () => {}

  private tint(): number {
    return 0xD6000000 + (themeColor(this.getUIContext(), surface) & 0xFFFFFF)
  }

  @Builder
  tool(symbolImage: Resource, label: string, tag: string, action: () => void) {
    Button({ type: ButtonType.Circle }) {
      Image(symbolImage).width(22).height(22).objectFit(ImageFit.Contain)
        .colorFilter(iconColor(this.getUIContext(), ink))
    }.width(44).height(44).backgroundColor(Color.Transparent)
    .id(tag).accessibilityText(label).onClick(action)
  }

  build() {
    Row({ space: 10 }) {
      Row() {
        this.tool($r('app.media.action_back'), '返回', 'back', this.goBack)
      }.width(44).height(44).backgroundColor(this.tint()).border({ color: line, width: 0.8, radius: 22 })
      .shadow({ radius: 7, color: '#13000000', offsetY: 2 }).attributeModifier(new TitleMaterial(this.reduced))
      Row() {
        if (this.total > 0) {
          Text(this.positionNumber + (this.total > 999 || this.total >= 100 && this.getUIContext().fp2px(1) > this.getUIContext().vp2px(1.1) ? '/' : ' / ') + this.total)
            .fontFamily(mono).fontColor(Color.White).maxFontScale(1.25)
            .maxLines(1).maxFontSize(12).minFontSize(8)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .borderRadius(18).backgroundColor('#73000000')
            .id('pageNumber').accessibilityText('第' + this.positionNumber + '页，共' + this.total + '页')
        }
      }.layoutWeight(1)
      Row() {
        this.tool($r('app.media.action_screen'), '从当前场次放映', 'playCurrent', this.playFrom)
        this.tool($r('app.media.action_share'), '分享票根', 'share', this.share)
        this.tool($r('app.media.action_edit'), '编辑记录', 'edit', this.edit)
      }.backgroundColor(this.tint()).border({ color: line, width: 0.8, radius: 26 })
      .shadow({ radius: 7, color: '#13000000', offsetY: 2 }).attributeModifier(new TitleMaterial(this.reduced))
    }.height(60).width('100%').padding({ left: 14, right: 14 })
  }
}
