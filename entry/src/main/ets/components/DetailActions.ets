import { Journal } from '../model/Journal'
import { mono, TitleMaterial } from './Design'
import { HomeGlyph, HomeSlot } from './Masthead'
import { easeInOutCurve, segment } from './TicketMotion'

@ComponentV2
export struct DetailActions {
  @Require @Param positionNumber: number
  @Require @Param total: number
  @Require @Param journal: Journal
  @Require @Param progress: number
  @Require @Param pull: number
  @Event goBack: () => void = () => {}
  @Event playFrom: () => void = () => {}
  @Event share: () => void = () => {}
  @Event edit: () => void = () => {}

  @Computed
  get shared(): boolean { return this.journal.originPage === 'home' }

  @Computed
  get wide(): boolean {
    return this.journal.navWidthVp - this.journal.insets.left - this.journal.insets.right >= 600
  }

  @Computed
  get change(): number { return this.shared ? easeInOutCurve(segment(this.progress, 0.12, 0.88)) : 1 }

  @Computed
  get numberAlpha(): number { return this.progress * Math.max(0, 1 - this.pull * 2.4) }

  @Builder
  tool(home: HomeSlot, symbolImage: Resource, label: string, tag: string, action: () => void) {
    Button({ type: ButtonType.Circle }) {
      Stack() {
        if (this.shared && this.change < 1) {
          HomeGlyph({ journal: this.journal, slot: home })
            .opacity(1 - this.change).scale({ x: 1 - this.change * 0.36, y: 1 - this.change * 0.36 })
        }
        SymbolGlyph(symbolImage).fontSize(21).fontColor([$r('sys.color.icon_primary')]).accessibilityLevel('no')
          .opacity(this.change).scale({ x: 0.64 + 0.36 * this.change, y: 0.64 + 0.36 * this.change })
      }.width(44).height(44)
    }.width(44).height(44).backgroundColor(Color.Transparent)
    .id(tag).accessibilityText(label).onClick(action)
  }

  build() {
    Row({ space: 10 }) {
      Row() {
        this.tool('stats', $r('sys.symbol.chevron_backward'), '返回', 'back', this.goBack)
      }.width(44).height(44).borderRadius(22).attributeModifier(new TitleMaterial(this.journal.motionReduced))
      Row() {
        if (this.total > 0) {
          Row() {
            Text(this.positionNumber + (this.total > 999 || this.total >= 100 && this.getUIContext().fp2px(1) > this.getUIContext().vp2px(1.1) ? '/' : ' / ') + this.total)
              .fontFamily(mono).fontColor($r('sys.color.font_primary')).maxFontScale(1.25)
              .maxLines(1).maxFontSize(12).minFontSize(8)
              .id('pageNumber').accessibilityText('第' + this.positionNumber + '页，共' + this.total + '页')
          }.padding({ left: 10, right: 10, top: 5, bottom: 5 }).borderRadius(18)
          .attributeModifier(new TitleMaterial(true)).hitTestBehavior(HitTestMode.None)
          .opacity(this.numberAlpha).scale({ x: 0.85 + 0.15 * this.numberAlpha, y: 0.85 + 0.15 * this.numberAlpha })
        }
      }.layoutWeight(1).justifyContent(this.wide ? FlexAlign.Center : FlexAlign.Start)
      .translate({ x: this.wide ? 44 : 0 })
      Row() {
        this.tool('search', $r('sys.symbol.play_square'), '从当前场次放映', 'playCurrent', this.playFrom)
        this.tool('sync', $r('sys.symbol.share'), '分享票根', 'share', this.share)
        this.tool('more', $r('sys.symbol.pencil_line'), '编辑记录', 'edit', this.edit)
      }.borderRadius(22).attributeModifier(new TitleMaterial(this.journal.motionReduced))
    }.height(60).width('100%').padding({ left: 14, right: 14 })
    .opacity(this.shared ? 1 : this.progress)
  }
}
