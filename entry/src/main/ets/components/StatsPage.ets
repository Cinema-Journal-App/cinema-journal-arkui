import { common } from '@kit.AbilityKit'
import { Film, YearBlock, RecordOptions } from '../model/Library'
import { Journal } from '../model/Journal'
import { GridAnchor, TileLayout } from '../model/HomeFeed'
import { logos } from '../model/Logos'
import { amount, changeLabel, CinemaRank, Comparison, FilmStatistics, period, Rewatch, Spend } from '../model/Statistics'
import { floatingTitle, accent, amber, Chevron, iconColor, ink, line, mono, muted, paper, serif, surface, PageFocus } from './Design'
import { Poster } from './Poster'
import { LibraryTile, UndoBar } from './Home'
import { minimalRevealScroll } from './TicketMotion'
import { ToolHeader } from './DiscoveryParts'
import { FormatChart, TrendChart, ViewingCalendar } from './StatsCharts'

const statsWidth = 1100
const statsMargin = 16
const yearGap = 8
const yearFont = 13
const yearLine = 16

@Styles
function statCard() {
  .width('100%').borderRadius(18).backgroundColor(surface).border({ color: line, width: .7 }).padding({ left: 14, right: 14, top: 12, bottom: 12 })
}

@ComponentV2
export struct StatsPage {
  @Require @Param journal: Journal
  @Local active: number = 0
  @Local span: number = 0
  @Local yearSpan: number = 0
  @Local fontScale: number = 1
  @Local spend: boolean = false
  private tabs: Scroller = new Scroller()
  private pager: SwiperController = new SwiperController()

  @Computed
  get years(): number[] {
    return [0].concat(this.journal.library.sections.map((s: YearBlock): number => s.year))
  }

  @Computed
  get yearWidth(): number {
    // 以「全部年份」为最宽标签，横滑停稳后两侧均为完整的年份。
    const minimum = 4 * yearFont * this.fontScale + 24
    if (!this.yearSpan) { return minimum }
    const columns = Math.max(1, Math.floor((this.yearSpan + yearGap) / (minimum + yearGap)))
    return (this.yearSpan + yearGap) / columns - yearGap
  }

  @Monitor('journal.library')
  reset(): void {
    if (this.active >= this.years.length) { this.choose(0) }
  }

  private highlight(i: number): void {
    if (i === this.active || i < 0 || i >= this.years.length) { return }
    this.active = i
    this.tabs.scrollToIndex(i, false, ScrollAlign.AUTO)
  }

  private choose(i: number): void {
    // 点选直接跳到目标年。横滑预览只更新高亮，避免反向驱动翻页。
    this.highlight(i)
    this.pager.changeIndex(i, false)
  }

  @Builder
  header() {
    ToolHeader({ inTitleBar: true, journal: this.journal, caption: '观影统计', reportYear: this.years[this.active] || this.years[1] || 0 })
  }

  build() {
    NavDestination() {
      Column() {
        Divider().color(line)
        if (this.years.length > 1) {
          Row() {
            List({ scroller: this.tabs, space: yearGap }) {
              ForEach(this.years, (year: number, i: number) => {
                ListItem() {
                  Text(year ? year + ' 年' : '全部年份')
                    .fontColor(this.active === i ? '#211806' : ink)
                    .fontSize(yearFont).fontWeight(FontWeight.Medium).maxLines(1).textAlign(TextAlign.Center)
                    .width(this.yearWidth).lineHeight(yearLine).padding({ top: 7, bottom: 7 })
                    .backgroundColor(this.active === i ? amber : surface)
                    .borderRadius(24).border({ color: line, width: .7 })
                    .focusable(true).accessibilitySelected(this.active === i).id('stats-' + year)
                    .onClick((): void => this.choose(i))
                }
              }, (year: number, i: number): string => year + '-' + i)
            }.width('100%').height(34 + this.fontScale * yearLine).id('statsYears')
            .listDirection(Axis.Horizontal).alignListItem(ListItemAlign.Center)
            .scrollSnapAlign(ScrollSnapAlign.START).scrollBar(BarState.Off)
            .onSizeChange((_old: SizeOptions, size: SizeOptions): void => {
              this.yearSpan = Number(size.width)
              this.tabs.scrollToIndex(this.active, false, ScrollAlign.AUTO)
            })
          }.width('100%').constraintSize({ maxWidth: statsWidth }).padding({ left: statsMargin, right: statsMargin })
          Divider().color(line)
          Swiper(this.pager) {
            Repeat<number>(this.years).each((page: RepeatItem<number>) => {
              StatsBody({ journal: this.journal, year: page.item, wide: this.span >= 720 * this.fontScale,
                fontScale: this.fontScale, spend: this.spend, changeMetric: (spend: boolean): void => { this.spend = spend } })
            }).key((y: number): string => y.toString()).virtualScroll({ reusable: false })
          }.loop(false).cachedCount(1).indicator(false).duration(this.journal.motionReduced ? 0 : 200)
          .width('100%').layoutWeight(1).id('statsPager')
          .onGestureSwipe((index: number, e: SwiperAnimationEvent): void => {
            if (this.span > 0) { this.highlight(index - Math.round(e.currentOffset / this.span)) }
          })
          .onAnimationStart((_from: number, to: number): void => this.highlight(to))
          .onChange((index: number): void => this.highlight(index))
        } else {
          Text('记下第一场电影后，这里会汇总你的场次、花费与偏好').padding(24).fontColor(muted)
        }
      }.width('100%').height('100%').padding(this.journal.insets.belowTitle).backgroundColor(paper).onAreaChange((old: Area, area: Area): void => {
        this.span = Number(area.width)
        this.fontScale = Math.max(1, (this.getUIContext().getHostContext() as common.UIAbilityContext).config.fontSizeScale ?? 1)
      })
    }.title({ builder: this.header, height: this.journal.insets.top + 60 }, floatingTitle).hideBackButton(true)
    .systemTransition(this.journal.pageTransition)
    .attributeModifier(new PageFocus(this.journal.openForms > 0))
  }
}

@ComponentV2
struct StatsBody {
  @Require @Param journal: Journal
  @Require @Param year: number
  @Require @Param wide: boolean
  @Require @Param fontScale: number
  @Param spend: boolean = false
  @Event changeMetric: (spend: boolean) => void = () => {}
  @Local stats?: FilmStatistics
  @Local error: boolean = false
  private pending: number = 0
  private scroller: Scroller = new Scroller()

  aboutToAppear(): void { this.read() }
  aboutToDisappear(): void { this.pending++ }

  @Monitor('year', 'journal.library')
  async read(): Promise<void> {
    const key = ++this.pending
    this.error = false
    const cached = this.journal.peekStatistics(this.year)
    if (cached) {
      this.stats = cached
      return
    }
    if (this.stats && (this.stats.selectedYear ?? 0) !== this.year) { this.stats = undefined }
    try {
      const report = await this.journal.statistics(this.year)
      if (this.pending === key) { this.stats = report }
    } catch {
      if (this.pending === key) { this.error = true }
    }
  }

  @Builder
  trend() {
    TrendChart({ points: this.year ? this.stats!.monthlyTrend : this.stats!.yearlyTrend,
      caption: this.year ? this.year + ' 年各月趋势' : '每年观影趋势', spend: this.spend, fontScale: this.fontScale,
      reduced: this.journal.motionReduced, changeMetric: (s: boolean): void => this.changeMetric(s) })
  }

  @Builder
  extra() {
    if (!this.year) {
      TrendChart({ points: this.stats!.monthlyTrend, caption: '月份分布（历年合计）', distribution: true, fontScale: this.fontScale })
    }
    if (this.stats!.rewatched.length) {
      Column({ space: 12 }) {
        Text('二刷榜').fontColor(ink).fontSize(15).fontWeight(FontWeight.Bold)
        Repeat<Rewatch>(this.stats!.rewatched).each((film: RepeatItem<Rewatch>) => {
          RewatchLine({ journal: this.journal, rank: film.item }).id('rewatch-' + film.index)
            .onClick((): void => this.journal.visits(film.item.title, film.item.recordIDs))
        }).key((r: Rewatch): string => r.title)
      }.alignItems(HorizontalAlign.Start).statCard().id('rewatches')
    }
  }

  @Builder
  venues() {
    Column({ space: 11 }) {
      Row() {
        Text('常去影院 TOP 10').fontColor(ink).fontSize(15).fontWeight(FontWeight.Bold).layoutWeight(1)
        Row({ space: 5 }) {
          Text('全部').fontSize(13).fontColor(accent)
          Chevron({ tint: accent, side: 10 })
        }.padding(7).id('allVenues')
          .onClick((): void => this.journal.panel('cinemas'))
      }.width('100%')
      if (!this.stats!.topCinemas.length) { Text('暂未记录影院').fontColor(muted).fontSize(13) }
      Repeat<CinemaRank>(this.stats!.topCinemas).each((r: RepeatItem<CinemaRank>) => {
        RankLine({ rank: r.item, order: r.index!, maximum: this.stats!.topCinemas[0].count }).id('rank-' + r.index)
          .onClick((): void => this.journal.cinema(r.item.region + '\n' + r.item.name.trim()))
      }).key((v: CinemaRank): string => v.region + '\n' + v.name)
    }.alignItems(HorizontalAlign.Start).statCard()
  }

  build() {
    Stack() {
      if (this.error) {
        Button('统计暂不可用，点此重试').backgroundColor(accent).onClick((): void => { this.read() })
      } else if (!this.stats) {
        LoadingProgress().color(accent).width(38).height(38)
      } else {
        List({ scroller: this.scroller, space: 13 }) {
          ListItem() {
            StatsOverview({ journal: this.journal, stats: this.stats, wide: this.wide, fontScale: this.fontScale })
          }
          if (this.stats.yoy) {
            ListItem() { CompareYears({ comparison: this.stats.yoy }) }
          }
          if (this.wide) {
            ListItem() {
              Row({ space: 14 }) {
                Column() { this.trend() }.layoutWeight(1)
                Column() { FormatChart({ stats: this.stats, fontScale: this.fontScale }) }.layoutWeight(1)
              }.width('100%').alignItems(VerticalAlign.Top)
            }
            ListItem() {
              Row({ space: 14 }) {
                Column() { this.venues() }.layoutWeight(1)
                Column({ space: 13 }) { this.extra() }.layoutWeight(1)
              }.width('100%').alignItems(VerticalAlign.Top)
            }
          } else {
            ListItem() { this.trend() }
            ListItem() { FormatChart({ stats: this.stats, fontScale: this.fontScale }) }
            ListItem() { this.venues() }
            if (!this.year || this.stats.rewatched.length) {
              ListItem() { Column({ space: 13 }) { this.extra() }.width('100%') }
            }
          }
          if (this.year) {
            ListItem() {
              ViewingCalendar({ journal: this.journal, stats: this.stats, year: this.year,
                reveal: (): void => this.scroller.scrollEdge(Edge.Bottom) })
            }
          }
        }.width('100%').constraintSize({ maxWidth: statsWidth }).height('100%').cachedCount(0)
        .padding({ left: statsMargin, right: statsMargin }).contentStartOffset(14).contentEndOffset(this.journal.insets.bottom + 44)
        .scrollBar(BarState.Off).id('statsBody-' + this.year)
      }
    }.width('100%').height('100%')
  }
}

@ComponentV2
struct StatsOverview {
  @Require @Param journal: Journal
  @Require @Param stats: FilmStatistics
  @Require @Param wide: boolean
  @Require @Param fontScale: number

  @Builder
  metric(label: string, n: number, icon: Resource, slot: number) {
    Column({ space: 5 }) {
      Row({ space: 6 }) {
        Image(icon).width(14).height(14).objectFit(ImageFit.Contain).colorFilter(iconColor(this.getUIContext(), accent))
        Text(label).fontSize(12).lineHeight(15).fontColor(muted).layoutWeight(1)
        if (slot === 2) { Chevron({ tint: accent, side: 10 }) }
      }.width('100%')
      Text(n.toString()).fontFamily(serif).fontSize(30).lineHeight(33).fontColor(ink).maxLines(1)
    }.alignItems(HorizontalAlign.Start).statCard().layoutWeight(1).id('metric-' + slot)
    .accessibilityGroup(true).accessibilityText(label + ' ' + n)
    .onClick((): void => { if (slot === 2) { this.journal.panel('cinemas') } })
  }

  @Builder
  firstPair() {
    this.metric('观影场次', this.stats.totalScreenings, $r('app.media.action_ticket'), 0)
    this.metric('不同影片', this.stats.uniqueFilms, $r('app.media.action_film'), 1)
  }

  @Builder
  lastPair() {
    this.metric('打卡影院', this.stats.uniqueCinemas, $r('app.media.action_cinema'), 2)
    this.metric('打卡城市', this.stats.uniqueRegions, $r('app.media.action_pin'), 3)
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 10 }) {
        this.firstPair()
        if (this.wide) { this.lastPair() }
      }.width('100%')
      if (!this.wide) { Row({ space: 10 }) { this.lastPair() }.width('100%') }
      Column({ space: 8 }) {
        Row({ space: 6 }) {
          Image($r('app.media.action_cost')).width(14).height(14).colorFilter(iconColor(this.getUIContext(), muted))
          Text('累计花费与均价').fontColor(muted).fontSize(12).lineHeight(15).layoutWeight(1)
          if (this.stats.spending.length > 1) { Text(this.stats.spending.length + ' 种币种').fontColor(muted).fontSize(11) }
        }.width('100%')
        if (!this.stats.spending.length) { Text('暂未记录票价').fontColor(muted).fontSize(13) }
        Repeat<Spend>(this.stats.spending).each((item: RepeatItem<Spend>) => {
          if (item.index !== 0) { Divider().color(line) }
          CurrencyLine({ cost: item.item, primary: item.index === 0, options: this.journal.options })
            .id('spend-' + item.item.currency)
        }).key((c: Spend): string => c.currency)
      }.alignItems(HorizontalAlign.Start).statCard()
    }.width('100%')
  }
}

@ComponentV2
struct CurrencyLine {
  @Require @Param cost: Spend
  @Require @Param options: RecordOptions
  @Param primary: boolean = false

  build() {
    Row({ space: 8 }) {
      Flex({ direction: FlexDirection.Row, wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
        Text(amount(this.cost, this.options)).fontColor(ink).fontFamily(serif).fontSize(this.primary ? 26 : 20)
          .lineHeight(this.primary ? 30 : 24).letterSpacing(-0.4).margin({ right: 10 }).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.cost.count + ' 场有票价').fontColor(muted).fontSize(11)
      }.layoutWeight(1)
      Column() {
        Text('均价').fontSize(10).lineHeight(13).fontColor(muted)
        Text(amount(this.cost, this.options, true)).fontSize(13).lineHeight(16).fontFamily(mono).fontWeight(FontWeight.Bold).fontColor(accent)
      }.alignItems(HorizontalAlign.End)
    }.width('100%')
  }
}

@ComponentV2
struct CompareYears {
  @Require @Param comparison: Comparison

  @Builder
  delta(label: string, current: string, previous: string, change: string, sign: number) {
    Column({ space: 5 }) {
      Flex({ wrap: FlexWrap.Wrap }) {
        Text(label + '  ').fontColor(muted).fontSize(12)
        Text(current).fontFamily(mono).fontSize(14).fontWeight(FontWeight.Bold).fontColor(ink)
      }
      Flex({ wrap: FlexWrap.Wrap }) {
        Text('去年 ' + previous + '  ').fontSize(11).fontColor(muted)
        Text(change).fontSize(11).fontWeight(FontWeight.Bold).fontColor(sign > 0 ? '#09996D' : sign < 0 ? accent : muted)
      }
    }.layoutWeight(1).alignItems(HorizontalAlign.Start)
  }

  build() {
    Column({ space: 11 }) {
      Text(period(this.comparison)).fontColor(muted).fontSize(12)
      Row({ space: 14 }) {
        this.delta('场次', this.comparison.count + ' 场', this.comparison.previousCount + ' 场',
          changeLabel(this.comparison.countDelta, this.comparison.countPercent), this.comparison.countDelta)
        if (this.comparison.previousCNYSpend > 0) {
          Divider().vertical(true).height(36).color(line)
          this.delta('人民币花费', '¥' + Math.round(this.comparison.cnySpend), '¥' + Math.round(this.comparison.previousCNYSpend),
            changeLabel(this.comparison.spendDelta, this.comparison.spendPercent, '¥'), this.comparison.spendDelta)
        }
      }.width('100%')
    }.alignItems(HorizontalAlign.Start).statCard().id('yoy')
  }
}

@ComponentV2
struct RankLine {
  @Require @Param rank: CinemaRank
  @Require @Param order: number
  @Require @Param maximum: number

  build() {
    Row({ space: 9 }) {
      Text((this.order + 1).toString().padStart(2, '0')).fontColor(this.order < 3 ? accent : muted)
        .fontFamily(mono).fontSize(11)
      if (this.rank.logo && logos.has(this.rank.logo)) {
        Image(logos.get(this.rank.logo)!.source).objectFit(ImageFit.Contain).width(32).height(32).borderRadius(8).clip(true)
      } else {
        Text((this.rank.chain || this.rank.name).slice(0, 2)).fontSize(10).fontColor(Color.White)
          .textAlign(TextAlign.Center).backgroundColor('#827E4A').width(32).height(32).borderRadius(8)
      }
      Column({ space: 5 }) {
        Row({ space: 10 }) {
          Column() {
            Text(this.rank.name).fontSize(13).fontWeight(FontWeight.Medium).fontColor(ink)
              .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.rank.region || '未填城市').fontSize(11).fontColor(muted)
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          Text(this.rank.count + ' 场').fontSize(12).fontColor(ink).fontFamily(mono)
        }.width('100%')
        Row() {
          Row().width((this.rank.count * 100 / this.maximum) + '%').height(4).borderRadius(2)
            .backgroundColor(this.order === 0 ? amber : muted)
        }.height(4).width('100%').borderRadius(2).backgroundColor(line)
      }.layoutWeight(1)
    }.width('100%').padding({ top: 3, bottom: 3 }).accessibilityGroup(true)
  }
}

@ComponentV2
struct RewatchLine {
  @Require @Param journal: Journal
  @Require @Param rank: Rewatch

  build() {
    Row({ space: 12 }) {
      if (this.journal.byId.has(this.rank.recordIDs[0])) {
        Poster({ film: this.journal.byId.get(this.rank.recordIDs[0])!, posterWidth: 36, corner: 5, lift: 2, pixels: 154 })
      }
      Text(this.rank.title).fontSize(14).fontWeight(FontWeight.Medium).fontColor(ink).layoutWeight(1)
      Text('×' + this.rank.count).fontColor(accent).fontFamily(mono).fontSize(14)
      Chevron().opacity(.65)
    }.width('100%').accessibilityGroup(true)
  }
}

@ComponentV2
export struct VisitsPage {
  @Require @Param journal: Journal
  @Local span: number = 0
  @Local fontScale: number = 1
  private scroller: Scroller = new Scroller()
  private anchor: GridAnchor = new GridAnchor(this.scroller)

  @Computed
  get items(): Film[] {
    return this.journal.visitIDs.filter((id: string): boolean => this.journal.byId.has(id))
      .map((id: string): Film => this.journal.byId.get(id)!)
  }

  @Computed
  get grid(): TileLayout {
    const width = this.span - this.journal.insets.left - this.journal.insets.right
    return new TileLayout(Math.max(100, width), this.journal.tickets, this.fontScale, this.journal.posterColumns)
  }

  @Computed
  get rows(): Film[][] {
    const rows: Film[][] = []
    const n = this.grid.columns
    for (let i = 0; i < this.items.length; i += n) { rows.push(this.items.slice(i, i + n)) }
    return rows
  }

  aboutToAppear(): void {
    this.journal.registerReveal('visits', this.revealSource)
  }

  aboutToDisappear(): void {
    this.anchor.save('')
    this.journal.unregisterReveal('visits', this.revealSource)
  }

  @Monitor('span', 'fontScale', 'journal.tickets', 'journal.posterColumns')
  reposition(): void {
    this.journal.keepDetailVisible(this.anchor, 'visits-')
    if (!this.anchor.id) { return }
    const index = this.items.findIndex((f: Film): boolean => f.record.id === this.anchor.id)
    if (index >= 0) { this.anchor.restore(this.getUIContext(), Math.floor(index / this.grid.columns), this.grid) }
  }

  private revealSource = (id: string): boolean => {
    const rowIdx = this.rows.findIndex((row: Film[]): boolean => row.some((f: Film): boolean => f.record.id === id))
    if (rowIdx < 0) { return false }
    return minimalRevealScroll(this.getUIContext(), this.scroller, 'visits-' + id, 'statsResults')
  }

  @Builder
  header() {
    ToolHeader({ inTitleBar: true, journal: this.journal, caption: this.journal.visitGroup, layoutAction: true })
  }

  build() {
    NavDestination() {
      Stack() {
        Column() {
          Text(this.items.length + ' 场').fontColor(muted).fontSize(12).padding(16).id('statsResultCount')
          if (this.span > 0) {
            List({ scroller: this.scroller, space: this.grid.gap }) {
              Repeat<Film[]>(this.rows).each((row: RepeatItem<Film[]>) => {
                ListItem() {
                  Row({ space: this.grid.gap }) {
                    Repeat<Film>(row.item).each((cell: RepeatItem<Film>) => {
                      LibraryTile({ journal: this.journal, recordId: cell.item.record.id, grid: this.grid, scene: 'visits-' })
                        .id('result-' + cell.item.record.id).onClick((): void => this.journal.open(cell.item, this.items, 'visits-', 'visits'))
                    }).key((film: Film): string => film.record.id)
                  }.width('100%').alignItems(VerticalAlign.Top).padding({ left: this.grid.margin, right: this.grid.margin })
                }
              }).key((items: Film[]): string => items[0].record.id).virtualScroll()
            }.width('100%').layoutWeight(1).id('statsResults').contentEndOffset(this.journal.insets.bottom + 64)
            .onScrollIndex((first: number): void => { this.anchor.first = first })
            .onDidScroll((_dy: number, state: ScrollState): void => this.anchor.track(state))
            .onScrollStop((): void => this.anchor.settle(this.rows[this.anchor.first]?.[0]?.record.id ?? ''))
          }
        }.width('100%').height('100%').alignItems(HorizontalAlign.Start)
        if (this.journal.undoable) { UndoBar({ journal: this.journal, span: this.span }) }
      }.width('100%').height('100%').padding(this.journal.insets.belowTitle).backgroundColor(paper)
      .onAreaChange((old: Area, area: Area): void => {
        this.span = Number(area.width)
        this.fontScale = (this.getUIContext().getHostContext() as common.UIAbilityContext).config.fontSizeScale ?? 1
      })
    }.title({ builder: this.header, height: this.journal.insets.top + 60 }, floatingTitle).hideBackButton(true)
    .systemTransition(this.journal.pageTransition)
    .attributeModifier(new PageFocus(this.journal.openForms > 0))
  }
}
