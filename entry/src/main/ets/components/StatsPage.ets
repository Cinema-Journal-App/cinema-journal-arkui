import { common } from '@kit.AbilityKit'
import { Film, YearBlock } from '../model/Library'
import { Journal } from '../model/Journal'
import { GridAnchor, TileLayout } from '../model/HomeFeed'
import { amount, FilmStatistics } from '../model/Statistics'
import { floatingTitle, accent, Chevron, ink, line, muted, paper, serif, surface, PageFocus } from './Design'
import { LibraryTile, UndoBar } from './Home'
import { minimalRevealScroll } from './TicketMotion'
import { ToolHeader } from './DiscoveryParts'
import { DeltaPill, ReviewSwitch, StatsTrend } from './StatsCharts'
import { StatsTaste } from './StatsTaste'
import { CalendarTarget, StatsLedger } from './StatsLedger'

@ComponentV2
export struct StatsPage {
  @Require @Param journal: Journal
  @Param initialYear: number = 0
  @Local active: number = 0
  @Local year: number = 0
  @Local span: number = 0
  @Local fontScale: number = 1
  @Local stats?: FilmStatistics
  @Local error: boolean = false
  @Local spend: boolean = false
  @Local scanning: boolean = false
  @Local target?: CalendarTarget
  private pending: number = 0

  @Computed
  get years(): number[] {
    return [0].concat(this.journal.library.sections.map((s: YearBlock): number => s.year))
  }

  @Computed
  get wide(): boolean { return this.span >= 720 * this.fontScale }

  @Computed
  get subtitle(): string {
    const s = this.stats
    if (!s) { return '' }
    const parts = [s.uniqueFilms + ' 部影片', s.uniqueCinemas + ' 家影院']
    const primary = s.spending[0]
    if (primary) {
      parts.push('累计 ' + amount(primary, this.journal.options) +
        ' · 场均 ' + amount(primary, this.journal.options, true))
    }
    return parts.join(' · ')
  }

  private choose(year: number): void {
    if (this.initialYear > 0 && year === 0) {
      this.journal.back()
      return
    }
    if (this.year === year) { return }
    this.target = undefined
    this.year = year
  }

  private drillDown(year: number): void {
    if (this.initialYear > 0) {
      this.choose(year)
    } else {
      this.journal.openStatsYear(year)
    }
  }

  private yearMenu(): MenuElement[] {
    return this.years.map((year: number): MenuElement => {
      return { value: year ? year + ' 年' : '全部年份', action: (): void => this.choose(year) }
    })
  }

  aboutToAppear(): void {
    if (this.initialYear > 0) { this.year = this.initialYear }
    this.read()
  }
  aboutToDisappear(): void { this.pending++ }

  @Monitor('year', 'journal.library')
  async read(): Promise<void> {
    const key = ++this.pending
    if (!this.years.includes(this.year)) {
      if (this.initialYear > 0) { this.journal.back() } else { this.choose(0) }
      return
    }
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
  header() {
    ToolHeader({ inTitleBar: true, journal: this.journal,
      caption: this.initialYear > 0 ? (this.year || this.initialYear) + ' 年统计' : '观影统计',
      reportYear: this.year || this.years[1] || 0 })
  }

  @Builder
  summary() {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        Text(this.stats ? String(this.stats.totalScreenings) : '—').fontFamily(serif).fontSize(42)
          .fontWeight(FontWeight.Bold).fontColor(ink).maxLines(1).flexShrink(1).minFontSize(22).maxFontSize(42).id('statsCount')
        Text('场').fontSize(16).fontColor(muted).margin({ top: 12 })
        if (this.stats?.yoy && this.stats.yoy.countDelta !== 0 && this.stats.yoy.previousCount > 0) {
          DeltaPill({ delta: this.stats.yoy.countDelta, percent: this.stats.yoy.countPercent })
        }
        Blank()
        Button({ type: ButtonType.Capsule }) {
          Row({ space: 7 }) {
            Text(this.year ? this.year + ' 年' : '全部年份').fontSize(13).fontWeight(600).fontColor(ink)
            Chevron({ tint: ink, side: 10 }).rotate({ angle: 90 })
          }.padding({ left: 14, right: 14, top: 9, bottom: 9 })
        }.backgroundColor(surface).padding(0).border({ width: .7, color: line }).id('statsYears').bindMenu(this.yearMenu())
      }.width('100%')
      Text(this.subtitle).fontSize(13).fontColor(muted).id('statsSubtitle')
      ReviewSwitch({ tag: 'statsTab', labels: ['趋势', '偏好', this.year ? '账单与日历' : '账单与足迹'],
        choice: this.active, full: true, reduced: this.journal.motionReduced,
        select: (i: number): void => { this.active = i } }).margin({ top: 6 })
    }.width('100%').alignItems(HorizontalAlign.Start).padding({ left: 16, right: 16, top: 6, bottom: 6 })
  }

  build() {
    NavDestination() {
      Column() {
        if (this.years.length > 1) {
          this.summary()
          if (this.error) {
            Button('统计暂不可用，点此重试').backgroundColor(accent).onClick((): void => { this.read() })
          } else if (!this.stats) {
            LoadingProgress().color(accent).width(38).height(38)
          } else {
            // 年份间会复用相同的制式和影院名称，三页共用同一次统计的快照。
            ForEach([this.stats], (report: FilmStatistics) => {
              Swiper() {
                StatsTrend({ stats: report, journal: this.journal, wide: this.wide, fontScale: this.fontScale,
                  spend: this.spend, scanning: this.scanning, changeMetric: (spend: boolean): void => { this.spend = spend },
                  scan: (active: boolean): void => { this.scanning = active },
                  choose: (year: number): void => this.drillDown(year),
                  calendar: (month: number, day: number): void => {
                    this.target = { month: month, day: day }
                    this.active = 2
                  } })
                StatsTaste({ stats: report, journal: this.journal, wide: this.wide, fontScale: this.fontScale })
                StatsLedger({ stats: report, journal: this.journal, wide: this.wide, target: this.target,
                  fontScale: this.fontScale, choose: (year: number): void => this.drillDown(year) })
              }.index(this.active).onChange((i: number): void => { this.active = i })
              .loop(false).cachedCount(2).indicator(false).duration(this.journal.motionReduced ? 0 : 200)
              .disableSwipe(this.scanning).width('100%').layoutWeight(1).id('statsPager')
            }, (report: FilmStatistics): string => (report.selectedYear ?? 0) + '-' + this.pending)
          }
        } else {
          Text('记下第一场电影后，这里会汇总你的场次、花费与偏好').padding(24).fontColor(muted)
        }
      }.width('100%').constraintSize({ maxWidth: 1100 }).height('100%').padding(this.journal.insets.belowTitle)
      .backgroundColor(paper).onAreaChange((_old: Area, area: Area): void => {
        this.span = Number(area.width)
        this.fontScale = Math.max(1, (this.getUIContext().getHostContext() as common.UIAbilityContext).config.fontSizeScale ?? 1)
      })
    }.backgroundColor(paper).title({ builder: this.header, height: this.journal.insets.top + 60 }, floatingTitle).hideBackButton(true)
    .systemTransition(this.journal.pageTransition)
    .attributeModifier(new PageFocus(this.journal.openForms > 0))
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
