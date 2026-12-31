import { Journal } from '../model/Journal'
import { Film, RecordOptions } from '../model/Library'
import { amount, daysInMonth, FilmStatistics, priceText, Spend, TrendPoint } from '../model/Statistics'
import { accent, amber, Chevron, iconColor, ink, line, mono, muted, serif, surface } from './Design'
import { Poster } from './Poster'

export interface CalendarTarget {
  month: number
  day: number
}

@Styles
function ledgerCard() {
  .width('100%').padding(14).borderRadius(18).backgroundColor(surface).border({ color: line, width: .7 })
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
        Text('场均').fontSize(10).lineHeight(13).fontColor(muted)
        Text(amount(this.cost, this.options, true)).fontSize(13).lineHeight(16).fontFamily(mono).fontWeight(FontWeight.Bold).fontColor(accent)
      }.alignItems(HorizontalAlign.End)
    }.width('100%')
  }
}

@ComponentV2
export struct StatsLedger {
  @Require @Param journal: Journal
  @Require @Param stats: FilmStatistics
  @Require @Param wide: boolean
  @Require @Param fontScale: number
  @Param target: CalendarTarget | undefined = undefined
  @Event choose: (year: number) => void = () => {}
  private scroller: Scroller = new Scroller()

  @Computed
  get years(): TrendPoint[] { return this.stats.yearlyTrend.slice().reverse() }

  @Computed
  get maximum(): number { return Math.max(1, ...this.years.map((p: TrendPoint): number => p.count)) }

  @Computed
  get reportYear(): number { return this.stats.selectedYear ?? this.years[0]?.year ?? 0 }

  @Monitor('target')
  reveal(): void {
    if (this.target) { this.scroller.scrollToIndex(this.wide ? 0 : 1, false, ScrollAlign.START) }
  }

  @Builder
  price(label: string, n: number, caption: string, id: string) {
    Column({ space: 4 }) {
      Text(label).fontSize(11).fontColor(muted)
      Text(priceText(n, this.stats.spending[0].currency, this.journal.options)).fontSize(15).fontFamily(mono)
        .fontWeight(600).fontColor(id ? accent : ink).maxLines(1).minFontSize(10).maxFontSize(15)
      Text(caption).fontSize(10).fontColor(muted).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
    }.layoutWeight(1).padding(3).id('price-' + label).onClick((): void => {
      const film = this.journal.byId.get(id)
      if (film) { this.journal.open(film, [film], '', 'stats') }
    })
  }

  @Builder
  bill() {
    Column({ space: 10 }) {
      Row() {
        Text('票价账单').fontSize(17).fontWeight(600).fontColor(ink).layoutWeight(1)
        if (this.stats.spending.length > 1) { Text(this.stats.spending.length + ' 种币种').fontSize(12).fontColor(muted) }
      }.width('100%')
      Column({ space: 12 }) {
        if (!this.stats.spending.length) { Text('暂未记录票价').fontColor(muted).fontSize(13) }
        Repeat<Spend>(this.stats.spending).each((item: RepeatItem<Spend>) => {
          if (item.index) { Divider().color(line) }
          CurrencyLine({ cost: item.item, primary: item.index === 0, options: this.journal.options }).id('spend-' + item.item.currency)
        }).key((c: Spend): string => c.currency)
        if (this.stats.priceSpread && this.stats.spending[0]?.count >= 2) {
          Divider().color(line)
          Row() {
            this.price('最低票价', this.stats.priceSpread.min, this.stats.priceSpread.minTitle, this.stats.priceSpread.minRecordID)
            Divider().vertical(true).height(38).color(line)
            this.price('中位数', this.stats.priceSpread.median, this.stats.priceSpread.currency, '')
            Divider().vertical(true).height(38).color(line)
            this.price('最高票价', this.stats.priceSpread.max, this.stats.priceSpread.maxTitle, this.stats.priceSpread.maxRecordID)
          }.width('100%')
        }
      }.ledgerCard()
    }.width('100%')
  }

  @Builder
  history() {
    if (this.stats.selectedYear) {
      ViewingCalendar({ journal: this.journal, stats: this.stats, target: this.target, fontScale: this.fontScale })
    } else {
      Column({ space: 10 }) {
        Text('历年账单').fontSize(17).fontWeight(600).fontColor(ink)
        Column() {
          Repeat<TrendPoint>(this.years).each((p: RepeatItem<TrendPoint>) => {
            if (p.index) { Divider().color(line) }
            Row({ space: 12 }) {
              Text(String(p.item.year)).fontFamily(serif).fontSize(18).fontColor(ink)
              Row() {
                Row().width(100 * p.item.count / this.maximum + '%').height(5).backgroundColor(amber).borderRadius(3)
              }.layoutWeight(1).backgroundColor(line).borderRadius(3)
              Column({ space: 2 }) {
                Text(p.item.count + ' 场').fontColor(ink).fontSize(13)
                Text('¥' + Math.round(p.item.cnySpend)).fontColor(muted).fontSize(11).fontFamily(mono)
              }.alignItems(HorizontalAlign.End).constraintSize({ minWidth: 58 })
              Chevron({ side: 11 })
            }.width('100%').padding({ top: 10, bottom: 10 }).id('bill-' + p.item.year)
            .onClick((): void => this.choose(p.item.year!))
          }).key((point: TrendPoint): string => String(point.year))
        }.ledgerCard()
      }.alignItems(HorizontalAlign.Start).width('100%')
    }
  }

  @Builder
  link(label: string, icon: Resource, route: string) {
    Row({ space: 12 }) {
      Image(icon).width(19).height(19).colorFilter(iconColor(this.getUIContext(), accent))
      Text(label).fontSize(14).fontColor(ink).layoutWeight(1)
      Chevron()
    }.width('100%').constraintSize({ minHeight: 48 }).id('review-' + route).onClick((): void => {
      if (route === 'annual') { this.journal.share('', this.reportYear) }
      else { this.journal.panel(route) }
    })
  }

  @Builder
  links() {
    Column({ space: 10 }) {
      Text('足迹与回顾').fontSize(17).fontColor(ink).fontWeight(600)
      Column() {
        this.link('观影地图', $r('app.media.action_map'), 'footprints')
        Divider().color(line)
        this.link('影院总览', $r('app.media.action_cinema'), 'cinemas')
        Divider().color(line)
        this.link('生成 ' + this.reportYear + ' 年度报告', $r('app.media.action_document'), 'annual')
      }.ledgerCard()
    }.alignItems(HorizontalAlign.Start).width('100%')
  }

  build() {
    List({ scroller: this.scroller, space: 22, initialIndex: this.target && !this.wide ? 1 : 0 }) {
      if (this.wide) {
        ListItem() {
          Row({ space: 16 }) {
            Column({ space: 22 }) {
              this.bill()
              this.links()
            }.layoutWeight(1)
            Column() { this.history() }.layoutWeight(1)
          }.width('100%').alignItems(VerticalAlign.Top)
        }
      } else {
        ListItem() { this.bill() }
        ListItem() { this.history() }
        ListItem() { this.links() }
      }
    }.width('100%').height('100%').padding({ left: 16, right: 16 }).contentStartOffset(14)
    .contentEndOffset(this.journal.insets.bottom + 44).scrollBar(BarState.Off).id('statsLedger')
  }
}

const months: number[] = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]
const weekdays: string[] = ['日', '一', '二', '三', '四', '五', '六']

@ComponentV2
struct ViewingCalendar {
  @Require @Param journal: Journal
  @Require @Param stats: FilmStatistics
  @Require @Param fontScale: number
  @Param target: CalendarTarget | undefined = undefined
  @Local month: number = 1
  @Local day: number = 0
  private tabs: Scroller = new Scroller()

  @Computed
  get weeks(): number[][] {
    const year = this.stats.selectedYear!
    const start = new Date(year, this.month - 1, 1).getDay()
    const length = daysInMonth(year, this.month)
    const rows: number[][] = []
    for (let i = 1 - start; i <= length; i += 7) {
      const row: number[] = []
      for (let d = i; d < i + 7; d++) { row.push(d) }
      rows.push(row)
    }
    return rows
  }

  @Computed
  get films(): Film[] {
    const ids = this.stats.dayRecordIDs?.[this.month + '-' + this.day]
    if (ids) {
      return ids.filter((id: string): boolean => this.journal.byId.has(id))
        .map((id: string): Film => this.journal.byId.get(id)!)
    }
    if (!this.count(this.day)) { return [] }
    return this.journal.library.items.filter((f: Film): boolean => f.viewingYear === this.stats.selectedYear &&
      f.month === this.month && Number(f.record.date.split('.')[2]) === this.day)
  }

  private count(d: number): number { return this.stats.dayCounts[this.month + '-' + d] ?? 0 }

  private select(month: number, day: number = 0): void {
    this.month = month
    this.day = day
    if (!day) {
      const end = daysInMonth(this.stats.selectedYear!, month)
      for (let i = 1; i <= end; i++) {
        if (this.count(i)) { this.day = i; break }
      }
    }
  }

  aboutToAppear(): void { this.resetDate() }

  @Monitor('stats', 'target')
  resetDate(): void {
    if (this.target) {
      this.select(this.target.month, this.target.day)
    } else {
      let latest = 0
      for (const key of Object.keys(this.stats.dayCounts)) {
        const parts = key.split('-')
        latest = Math.max(latest, Number(parts[0]) * 100 + Number(parts[1]))
      }
      const last = this.stats.monthlyTrend.filter((p: TrendPoint): boolean => p.count > 0).pop()
      this.select(Math.floor(latest / 100) || last?.month || 1, latest % 100)
    }
  }

  @Monitor('month')
  centerMonth(): void { this.tabs.scrollToIndex(this.month - 1, false, ScrollAlign.CENTER) }

  @Builder
  monthMenu() {
    List({ scroller: this.tabs, space: 6, initialIndex: this.month - 1 }) {
      ForEach(months, (m: number) => {
        ListItem() {
          Column({ space: 3 }) {
            Text(m + '月').fontSize(13).fontWeight(600).fontColor(m === this.month ? '#211806' : ink)
            Text('●').fontSize('6vp').lineHeight('6vp').fontColor(this.stats.monthlyTrend[m - 1]?.count ?
              m === this.month ? '#613909' : amber : Color.Transparent)
          }.padding({ top: 7, bottom: 6, left: 13, right: 13 }).backgroundColor(m === this.month ? amber : line).borderRadius(24)
        }.id('month-' + m).accessibilitySelected(this.month === m).onClick((): void => this.select(m))
      }, (m: number): string => String(m))
    }.width('100%').height(26 + 18 * this.fontScale).listDirection(Axis.Horizontal).scrollBar(BarState.Off)
    .alignListItem(ListItemAlign.Center).id('calendarMonths')
  }

  @Builder
  grid() {
    Row({ space: 4 }) {
      ForEach(weekdays, (w: string) => {
        Text(w).fontSize(11).fontColor(muted).layoutWeight(1).textAlign(TextAlign.Center)
      }, (w: string): string => w)
    }.width('100%')
    Column({ space: 4 }) {
      Repeat<number[]>(this.weeks).each((week: RepeatItem<number[]>) => {
        Row({ space: 4 }) {
          ForEach(week.item, (d: number) => {
            if (d > 0 && d <= daysInMonth(this.stats.selectedYear!, this.month)) {
              Column({ space: 1 }) {
                Text(String(d)).fontSize(13).fontWeight(this.count(d) ? 600 : 400)
                  .fontColor(this.count(d) > 1 ? '#211806' : this.count(d) ? ink : muted)
                if (this.count(d) > 1) { Text(this.count(d) + '场').fontSize(9).fontColor('#492F09') }
              }.layoutWeight(1).height(16 + 28 * this.fontScale).justifyContent(FlexAlign.Center).borderRadius(10)
              .backgroundColor(this.count(d) > 1 ? amber : this.count(d) ? '#4DF59E0B' : Color.Transparent)
              .border({ width: 1.5, color: this.day === d ? accent : Color.Transparent })
              .id('day-' + this.month + '-' + d).accessibilityText(this.month + '月' + d + '日，' + this.count(d) + '场')
              .onClick((): void => { this.day = this.day === d ? 0 : d })
            } else {
              Row().layoutWeight(1)
            }
          }, (d: number): string => String(d))
        }.width('100%')
      }).key((week: number[]): string => this.month + '-' + week[0])
    }.width('100%')
  }

  private ticketCaption(film: Film): string {
    const name = film.record.cinema
    const cinema = name === '?' || name === '？' ? '' : name
    return [cinema, film.shortFormat].filter((part: string): boolean => part.length > 0).join(' · ') || '观影记录'
  }

  @Builder
  tickets() {
    Divider().color(line)
    Text(this.month + ' 月 ' + this.day + ' 日 · ' + (this.films.length ? this.films.length + ' 场' : '未观影'))
      .fontSize(13).fontWeight(600).fontColor(ink).id('dateInfo')
    Repeat<Film>(this.films).each((f: RepeatItem<Film>) => {
      Row({ space: 10 }) {
        Poster({ film: f.item, posterWidth: 34, corner: 5, lift: 2, pixels: 154 })
        Column({ space: 4 }) {
          Text(f.item.record.title).fontSize(14).fontWeight(600).fontColor(ink)
          Text(this.ticketCaption(f.item)).fontSize(11).fontColor(muted)
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        if (f.item.record.price !== null) { Text(f.item.priceLabel).fontSize(12).fontColor(accent) }
        Chevron({ side: 10 })
      }.width('100%').id('dayFilm-' + f.item.record.id).onClick((): void => this.journal.open(f.item, this.films, '', 'stats'))
    }).key((f: Film): string => f.record.id)
  }

  build() {
    Column({ space: 10 }) {
      Row() {
        Text(this.stats.selectedYear + ' 年观影日历').fontSize(17).fontWeight(600).fontColor(ink).layoutWeight(1)
        Text('共观影 ' + this.stats.activeDays + ' 天').fontSize(12).fontColor(muted).id('activeDays')
      }.width('100%')
      Column({ space: 12 }) {
        this.monthMenu()
        this.grid()
        Row({ space: 5 }) {
          if (this.stats.busiestDay) {
            Text('最多 ' + this.stats.busiestDay.month + '月' + this.stats.busiestDay.day + '日（' +
              this.stats.busiestDay.count + ' 场）›').fontSize(11).fontColor(accent).layoutWeight(1)
              .padding({ top: 7, bottom: 7 }).id('peakDay').onClick((): void => {
                const peak = this.stats.busiestDay!
                this.select(peak.month, peak.day)
              })
          } else {
            Text('暂无完整日期').fontSize(11).fontColor(muted).layoutWeight(1)
          }
          Row().width(10).height(10).borderRadius(3).backgroundColor('#4DF59E0B')
          Text('1 场').fontSize(10).fontColor(muted)
          Row().width(10).height(10).borderRadius(3).backgroundColor(amber)
          Text('2+ 场').fontSize(10).fontColor(muted)
        }.width('100%')
        if (this.day) { this.tickets() }
      }.alignItems(HorizontalAlign.Start).ledgerCard().id('calendar')
    }.width('100%')
  }
}
