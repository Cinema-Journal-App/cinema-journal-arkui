import { FormSheet } from './PanelParts'
import { Candidate, filmProblem } from '../model/FilmCatalog'
import { requestFilm } from '../model/FilmNetwork'
import { Film } from '../model/Library'
import { Journal } from '../model/Journal'
import { accent, EmptyState, ink, line, mono, muted, onAccent, paper, surface } from './Design'
import { QueryField, ToolHeader } from './DiscoveryParts'
import { CoverImage } from './Poster'
import { RouteMotion, motionFor } from '../model/RouteMotion'

@ComponentV2
export struct PosterChooser {
  @Require @Param journal: Journal
  @Local query: string = ''
  @Local searching: boolean = false
  @Local message: string = ''
  @Local candidates: Candidate[] = []
  private generation: number = 0
  private title: string = ''
  private scroller: Scroller = new Scroller()
  @Local private routeM: RouteMotion = new RouteMotion()

  @Computed
  get movie(): Film | undefined {
    const films = this.journal.library.items
    for (let i = films.length - 1; i >= 0; i--) {
      if (films[i].record.title === this.journal.posterTitle) { return films[i] }
    }
    return undefined
  }

  aboutToAppear(): void {
    this.title = this.journal.posterTitle
    this.query = this.title
    this.search()
  }

  aboutToDisappear(): void { this.generation++ }

  @Monitor('journal.keys')
  refresh(): void { this.search() }

  private async search(): Promise<void> {
    const term = this.query.trim()
    const key = this.journal.keys.tmdb
    const serial = ++this.generation
    this.message = ''
    if (this.candidates.length) { this.scroller.scrollToIndex(0) }
    this.candidates = []
    this.searching = false
    if (!key || !term) { return }
    this.searching = true
    try {
      const raw = await requestFilm({ action: 'candidates', key: key, title: term })
      if (serial === this.generation) { this.candidates = JSON.parse(raw) as Candidate[] }
    } catch (e) {
      if (serial === this.generation) { this.message = filmProblem((e as Error).message ?? '', 'TMDB') }
    } finally {
      if (serial === this.generation) { this.searching = false }
    }
  }

  build() {
    NavDestination() {
      FormSheet({ journal: this.journal }) {
        Column() {
          ToolHeader({ journal: this.journal, caption: '换海报' })
          QueryField({ keyName: 'posterQuery', currentText: this.query, prompt: '片名、原名或英文名',
            submitButton: true, update: (s: string): void => { this.query = s }, submit: (): void => { this.search() } })
            .constraintSize({ maxWidth: 760 })
          List({ space: 11, scroller: this.scroller }) {
            ListItem() {
              Column({ space: 8 }) {
                if (!this.movie) {
                  Text('这部影片已不在片库中').fontSize(15).fontColor(ink)
                } else if (!this.journal.keys.tmdb) {
                  Column({ space: 12 }) {
                    EmptyState({ headline: '还没填 TMDB Key', detail: '填写后即可搜索影片，为同名场次换海报。',
                      glyph: $r('app.media.action_key') })
                    Button('海报与评分设置').fontSize(14).fontColor(onAccent).backgroundColor(accent)
                      .id('posterKeys').onClick((): void => this.journal.panel('keys'))
                  }.width('100%').padding({ bottom: 26 })
                } else if (this.message) {
                  Text(this.message).fontSize(14).fontColor($r('app.color.remove'))
                  Flex({ wrap: FlexWrap.Wrap }) {
                    Button('重试').fontColor(accent).backgroundColor(Color.Transparent).fontSize(14)
                      .onClick((): void => { this.search() })
                    Button('海报与评分设置').fontColor(accent).backgroundColor(Color.Transparent).fontSize(14)
                      .id('posterErrorKeys').onClick((): void => this.journal.panel('keys'))
                  }
                } else if (this.searching) {
                  LoadingProgress().width(28).height(28).color(accent).alignSelf(ItemAlign.Center)
                } else if (!this.candidates.length) {
                  Text('没有找到，试试原名或英文名。').fontColor(muted).fontSize(14)
                } else {
                  Text('《' + this.title + '》的所有场次使用同一张海报').fontSize(13).fontColor(muted)
                }
              }.alignItems(HorizontalAlign.Start).width('100%').padding({ top: 12 })
            }
            if (this.movie) {
              Repeat<Candidate>(this.candidates).each((entry: RepeatItem<Candidate>) => {
                ListItem() {
                  Row({ space: 12 }) {
                    Stack() {
                      Text(entry.item.match.title).fontColor(Color.White).fontSize(12).maxLines(5).padding(7)
                      if (entry.item.match.poster) {
                        CoverImage({ path: entry.item.match.poster ?? '', pixels: 154 })
                      }
                    }.width(56).height(84).backgroundColor(this.movie?.topColor ?? '#245463').borderRadius(7).clip(true)
                    Column({ space: 4 }) {
                      Text() {
                        Span(entry.item.match.title).fontColor(ink).fontSize(15).fontWeight(FontWeight.Medium)
                        if (entry.item.match.year) {
                          Span('  ' + entry.item.match.year).fontSize(12).fontFamily(mono).fontColor(muted)
                        }
                      }
                      if (entry.item.originalTitle && entry.item.originalTitle !== entry.item.match.title) {
                        Text(entry.item.originalTitle).fontSize(12).fontColor(muted)
                          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                      }
                      if (entry.item.overview) {
                        Text(entry.item.overview).fontSize(12).fontColor(muted).lineHeight(17)
                          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
                      }
                    }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                    if (entry.item.match.id === this.movie?.poster?.id) {
                      Text('✓').fontSize(14).fontWeight(FontWeight.Bold).fontColor(onAccent)
                        .width(20).height(20).textAlign(TextAlign.Center).backgroundColor(accent).borderRadius(10)
                        .accessibilityText('当前')
                    }
                  }.width('100%').alignItems(VerticalAlign.Top).padding(13).backgroundColor(surface).borderRadius(14)
                  .border({ color: entry.item.match.id === this.movie?.poster?.id ? accent : line, width: 1 })
                  .id('candidate-' + entry.item.match.id)
                  .onClick((): void => { this.journal.choosePoster(this.title, entry.item.match) })
                }
              }).key((entry: Candidate): string => entry.match.id.toString())
            }
            if (this.movie?.poster) {
              ListItem() {
                Button('不匹配任何影片（用文字海报）').width('100%').height(48).borderRadius(14)
                  .fontSize(14).fontColor($r('app.color.remove')).backgroundColor(surface).id('textOnly')
                  .onClick((): void => { this.journal.choosePoster(this.title, null) })
              }
            }
          }.width('100%').constraintSize({ maxWidth: 760 }).layoutWeight(1).padding({ left: 16, right: 16 })
          .contentEndOffset(this.journal.panelBottom + 40).scrollBar(BarState.Off).id('posterResults').enabled(!this.journal.busy)
        }.width('100%').height('100%').backgroundColor(paper)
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
