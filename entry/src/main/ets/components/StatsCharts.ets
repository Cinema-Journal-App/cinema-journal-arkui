import { Journal } from '../model/Journal'
import { Film } from '../model/Library'
import { daysInMonth, FilmStatistics, FormatPart, heat, rgb, TrendPoint } from '../model/Statistics'
import { accent, amber, ink, line, mono, muted, serif, surface, themeColor } from './Design'

@Styles
function graphCard() {
  .width('100%').padding(14).backgroundColor(surface).borderRadius(18).border({ color: line, width: .7 })
}

@ComponentV2
export struct ReviewSwitch {
  @Require @Param labels: string[]
  @Require @Param tag: string
  @Require @Param choice: number
  @Require @Param reduced: boolean
  @Event select: (idx: number) => void = () => {}
  @Local private segments: Area[] = []

  build() {
    Stack({ alignContent: Alignment.Start }) {
      if (this.segments[this.choice]) {
        Row().height(this.segments[this.choice].height).borderRadius(21).backgroundColor(surface)
          .shadow({ radius: 4, offsetY: 1, color: '#1A000000' })
          .width(this.segments[this.choice].width).translate({ x: Number(this.segments[this.choice].position.x) })
          .animation({ duration: this.reduced ? 0 : 190, curve: Curve.EaseOut })
          .hitTestBehavior(HitTestMode.None)
      }
      Row() {
        Repeat<string>(this.labels).each((i: RepeatItem<string>) => {
          Text(i.item).fontSize(12.5).lineHeight(16).fontColor(ink).fontWeight(i.index === this.choice ? FontWeight.Bold : FontWeight.Medium)
            .padding({ left: 13, right: 13, top: 5, bottom: 5 }).accessibilitySelected(i.index === this.choice)
            .onAreaChange((old: Area, area: Area): void => {
              if (old.width !== area.width || old.height !== area.height || old.position.x !== area.position.x) {
                this.segments[i.index!] = area
              }
            })
            .id(this.tag + '-' + i.index).onClick((): void => this.select(i.index!))
        }).key((label: string): string => label)
      }
    }.backgroundColor(line).padding(3).borderRadius(24)
  }
}

function pointLabel(p: TrendPoint): string { return p.year ? p.year + ' 年' : p.month + ' 月' }

@ComponentV2
export struct TrendChart {
  @Require @Param points: TrendPoint[]
  @Require @Param caption: string
  @Param distribution: boolean = false
  @Param spend: boolean = false
  @Param reduced: boolean = false
  @Param fontScale: number = 1
  @Event changeMetric: (s: boolean) => void = () => {}
  @Local selected: number = -1
  @Local span: number = 0
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true))
  private ready: boolean = false

  @Computed
  get name(): string { return this.distribution ? 'monthly' : 'trend' }

  @Computed
  get readout(): string {
    const p = this.points[this.selected]
    if (p) { return pointLabel(p) + ' · ' + p.count + ' 场 · ¥' + Math.round(p.cnySpend) }
    if (!this.points.length) { return '' }
    if (this.spend) {
      const sum = this.points.reduce((n: number, v: TrendPoint): number => n + v.cnySpend, 0)
      return '人民币票价累计 ¥' + Math.round(sum) + '（点击节点查看明细）'
    }
    const peak = this.points.reduce((best: TrendPoint, v: TrendPoint): TrendPoint => v.count > best.count ? v : best)
    return this.distribution ? '最多 ' + peak.month + ' 月（' + peak.count + ' 场）' :
      '峰值 ' + pointLabel(peak) + ' · ' + peak.count + ' 场（点击柱条查看明细）'
  }

  @Computed
  get step(): number {
    const needed = this.points[0]?.year ? 29 : 18
    return Math.max(1, Math.ceil(this.points.length * needed * this.fontScale / Math.max(1, this.span - 34)))
  }

  @Monitor('spend', 'points', 'selected', 'span')
  paint(): void {
    if (!this.ready || this.span < 40 || !this.points.length) { return }
    const ctx = this.ctx
    const dark = (themeColor(this.getUIContext(), ink) & 255) > 128
    const color = this.distribution ? (dark ? '#A68AFF' : '#7743ED') :
      this.spend ? (dark ? '#4CDDB1' : '#00897C') : '#F59E0B'
    const width = this.span - 34
    const h = this.distribution ? 118 : 182
    const values = this.points.map((p: TrendPoint): number => this.spend ? p.cnySpend : p.count)
    const high = Math.max(1, ...values)
    const base = Math.pow(10, Math.floor(Math.log10(high)))
    const gap = Math.ceil(([.25, .5, 1, 2, 2.5].find((n: number): boolean => n * base * 4 >= high) ?? 2.5) * base)
    const rows = Math.ceil(high / gap)
    const unit = width / values.length
    const y = values.map((n: number): number => 8 + h * (1 - n / (rows * gap)))
    ctx.clearRect(0, 0, this.span, h + 16)
    ctx.save()
    ctx.font = '10vp sans-serif'
    ctx.fillStyle = rgb(themeColor(this.getUIContext(), muted))
    ctx.textAlign = 'right'
    ctx.strokeStyle = dark ? '#3D3834' : '#EAE6DF'
    ctx.setLineDash([3, 3])
    ctx.lineWidth = .7
    for (let r = 0; r <= rows; r++) {
      const top = 8 + h * (1 - r / rows)
      ctx.fillText((gap * r).toString(), 28, top + 3, 28)
      ctx.beginPath()
      ctx.moveTo(34, top)
      ctx.lineTo(this.span, top)
      ctx.stroke()
    }
    ctx.setLineDash([])
    ctx.strokeStyle = color
    if (this.selected >= 0) {
      const x = 34 + unit * (this.selected + .5)
      ctx.globalAlpha = .4
      ctx.beginPath()
      ctx.moveTo(x, 8)
      ctx.lineTo(x, 8 + h)
      ctx.stroke()
      ctx.globalAlpha = 1
    }
    if (this.spend) {
      ctx.lineWidth = 2.5
      ctx.beginPath()
      ctx.moveTo(34 + unit / 2, y[0])
      for (let i = 1; i < y.length; i++) {
        const middle = 34 + unit * i
        ctx.bezierCurveTo(middle, y[i - 1], middle, y[i], middle + unit / 2, y[i])
      }
      ctx.stroke()
      ctx.lineTo(this.span - unit / 2, h + 8)
      ctx.lineTo(34 + unit / 2, h + 8)
      const gradient = ctx.createLinearGradient(0, 0, 0, h + 8)
      gradient.addColorStop(0, (dark ? '#504CDDB1' : '#5000897C'))
      gradient.addColorStop(1, (dark ? '#034CDDB1' : '#0300897C'))
      ctx.fillStyle = gradient
      ctx.fill()
    }
    ctx.fillStyle = color
    for (let i = 0; i < values.length; i++) {
      const x = 34 + unit * (i + .5)
      if (this.spend) {
        if (values[i] > 0 || i === this.selected) {
          ctx.beginPath()
          ctx.arc(x, y[i], i === this.selected ? 5 : 3, 0, 2 * Math.PI)
          ctx.fill()
        }
      } else if (values[i] > 0) {
        const w = Math.min(34, unit * .62)
        const r = Math.min(4, w / 3, (h + 8 - y[i]) / 2)
        ctx.globalAlpha = this.selected < 0 || this.selected === i ? 1 : .36
        ctx.beginPath()
        ctx.moveTo(x - w / 2, h + 8)
        ctx.lineTo(x - w / 2, y[i] + r)
        ctx.arcTo(x - w / 2, y[i], x, y[i], r)
        ctx.lineTo(x + w / 2 - r, y[i])
        ctx.arcTo(x + w / 2, y[i], x + w / 2, y[i] + r, r)
        ctx.lineTo(x + w / 2, h + 8)
        ctx.closePath()
        ctx.fill()
      }
    }
    ctx.restore()
  }

  build() {
    Column({ space: 10 }) {
      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween, alignItems: ItemAlign.Center }) {
        Text(this.caption).fontWeight(FontWeight.Bold).fontSize(15).fontColor(ink)
        if (!this.distribution) {
          ReviewSwitch({ tag: 'metricMode', labels: ['场次', '花费'], choice: this.spend ? 1 : 0, reduced: this.reduced,
            select: (i: number): void => this.changeMetric(i === 1) })
        }
      }.width('100%')
      Text(this.readout).fontSize(11).fontColor(this.selected < 0 ? muted : accent).id(this.name + '-value')
      Stack({ alignContent: Alignment.TopStart }) {
        Canvas(this.ctx).width('100%').height(this.distribution ? 134 : 198)
          .onReady((): void => { this.ready = true; this.paint() })
          .onAreaChange((old: Area, area: Area): void => { this.span = Number(area.width) })
        Row() {
          Repeat<TrendPoint>(this.points).each((p: RepeatItem<TrendPoint>) => {
            Column() {
              Blank()
              Text(p.index! % this.step === 0 ? String(p.item.year ?? p.item.month) : '').maxLines(1)
                .fontSize(10).fontColor(this.selected === p.index ? accent : muted)
            }.height('100%').layoutWeight(1).id(this.name + '-' + p.index)
            .accessibilityText(pointLabel(p.item) + '，' + p.item.count + ' 场，人民币 ' + p.item.cnySpend + ' 元')
            .onClick((): void => { this.selected = this.selected === p.index ? -1 : p.index! })
          }).key((p: TrendPoint): string => pointLabel(p))
        }.width('100%').height('100%').padding({ left: 34 })
      }.width('100%').height((this.distribution ? 134 : 198) + this.fontScale * 14)
      if (this.spend) { Text('花费趋势仅统计人民币票价').fontColor(muted).fontSize(11) }
    }.alignItems(HorizontalAlign.Start).graphCard().id(this.name)
  }
}

@ComponentV2
export struct FormatChart {
  @Require @Param stats: FilmStatistics
  @Param fontScale: number = 1
  @Local selected: number = -1
  @Local span: number = 0
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true))
  private ready: boolean = false

  @Computed
  get part(): FormatPart | undefined { return this.stats.formats[this.selected] }

  @Monitor('stats', 'selected')
  paint(): void {
    if (!this.ready) { return }
    const ctx = this.ctx
    ctx.clearRect(0, 0, 198, 198)
    ctx.save()
    let cursor = -Math.PI / 2
    this.stats.formats.forEach((part: FormatPart, index: number): void => {
      const arc = 2 * Math.PI * part.share
      const gap = this.stats.formats.length < 2 ? 0 : Math.min(.042, arc * .16)
      ctx.beginPath()
      ctx.strokeStyle = rgb(part.colorHex)
      ctx.lineWidth = index === this.selected ? 38 : 33
      ctx.globalAlpha = !this.part || index === this.selected ? 1 : .28
      ctx.arc(99, 99, 75, cursor + gap / 2, cursor + arc - gap / 2)
      ctx.stroke()
      cursor += arc
    })
    ctx.restore()
  }

  private pick(event: ClickEvent): void {
    const x = event.x - 99
    const y = event.y - 99
    if (Math.hypot(x, y) < 54) { this.selected = -1; return }
    const fraction = (Math.atan2(y, x) / (2 * Math.PI) + 1.25) % 1
    let arc = 0
    const i = this.stats.formats.findIndex((v: FormatPart): boolean => { arc += v.share; return arc >= fraction })
    this.selected = this.selected === i ? -1 : i
  }

  build() {
    Column({ space: 10 }) {
      Text('制式分布').width('100%').fontSize(15).fontWeight(FontWeight.Bold).fontColor(ink)
      Stack() {
        Canvas(this.ctx).width(198).height(198).onReady((): void => { this.ready = true; this.paint() })
        Column() {
          Text(this.part ? Math.round(this.part.share * 100) + '%' : this.stats.totalScreenings.toString())
            .fontFamily(serif).fontSize(29).fontColor(ink).maxLines(1).id('formatValue')
          Text(this.part?.category ?? '共 ' + this.stats.formats.length + ' 种制式').fontSize(11).fontColor(muted)
        }.width(110)
      }.width(198).height(198).onClick((e: ClickEvent): void => this.pick(e))
      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween }) {
        Repeat<FormatPart>(this.stats.formats).each((part: RepeatItem<FormatPart>) => {
          Row({ space: 5 }) {
            Row().width(9).height(9).borderRadius(5).backgroundColor(rgb(part.item.colorHex))
            Text(part.item.category).fontSize(12).fontColor(ink).layoutWeight(1)
            Text(part.item.count.toString()).fontSize(11).fontFamily(mono).fontColor(ink)
            Text(Math.round(part.item.share * 100) + '%').fontSize(10).fontColor(muted)
          }.padding(9).width(this.span < 284 * this.fontScale ? '100%' : '49%').borderRadius(24)
          .backgroundColor(this.selected === part.index ? '#33F59E0B' : line)
          .margin({ bottom: 6 }).id('format-' + part.index).accessibilitySelected(this.selected === part.index)
          .onClick((): void => { this.selected = this.selected === part.index ? -1 : part.index! })
        }).key((f: FormatPart): string => f.category)
      }.width('100%').onAreaChange((old: Area, a: Area): void => { this.span = Number(a.width) })
    }.graphCard().id('formats')
  }
}

const months: number[] = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]

@ComponentV2
export struct ViewingCalendar {
  @Require @Param journal: Journal
  @Require @Param stats: FilmStatistics
  @Require @Param year: number
  @Event reveal: () => void = () => {}
  @Local month: number = 0
  @Local day: number = 0

  @Computed
  get selected(): Film[] {
    if (!this.month || !this.day) { return [] }
    return this.journal.library.items.filter((f: Film): boolean =>
      f.viewingYear === this.year && f.month === this.month && Number(f.record.date.split('.')[2]) === this.day)
  }

  @Computed
  get summary(): string {
    const peak = this.stats.busiestDay
    return '共观影 ' + this.stats.activeDays + ' 天' + (peak ? ' · 最多 ' + peak.month + '月' + peak.day +
      '日（' + peak.count + ' 场）' : '')
  }

  private choose(m: number, d: number): void {
    const clear = this.month === m && this.day === d
    this.month = clear ? 0 : m
    this.day = clear ? 0 : d
  }

  build() {
    Column({ space: 10 }) {
      Text(this.year + ' 年观影日历').fontWeight(FontWeight.Bold).fontSize(15).fontColor(ink)
      Text(this.summary).fontColor(muted).fontSize(12).id('activeDays')
      Column({ space: 1 }) {
        Repeat<number>(months).each((m: RepeatItem<number>) => {
          CalendarMonth({ month: m.item, stats: this.stats, selected: m.item === this.month ? this.day : 0,
            choose: (d: number): void => this.choose(m.item, d) })
        }).key((m: number): string => m.toString())
      }.width('100%')
      Row({ space: 4 }) {
        Blank()
        Text('少').fontSize(10).fontColor(muted)
        ForEach([0, 1, 2, 3], (n: number) => {
          Row().width(9).height(9).backgroundColor(n === 0 ? line : accent).opacity(n === 0 ? 1 : heat(n)).borderRadius(2)
        }, (n: number): string => String(n))
        Text('多').fontSize(10).fontColor(muted)
      }.width('100%')
      if (this.day) {
        Divider().color(line)
        Text(this.month + ' 月 ' + this.day + ' 日 · ' + (!this.selected.length ? '未观影' : this.selected.length + ' 场'))
          .fontSize(13).fontColor(accent).id('dateInfo')
        Repeat<Film>(this.selected).each((cell: RepeatItem<Film>) => {
          Row({ space: 10 }) {
            Text(cell.item.record.title).layoutWeight(1).fontSize(14).fontColor(ink)
            Text(cell.item.shortFormat + '   ›').fontColor(muted).fontSize(12)
          }.width('100%').constraintSize({ minHeight: 40 }).id('dayFilm-' + cell.item.record.id)
          .onClick((): void => this.journal.open(cell.item, this.selected, '', 'stats'))
        }).key((f: Film): string => f.record.id)
      }
    }.alignItems(HorizontalAlign.Start).graphCard().id('calendar')
    .onAreaChange((old: Area, area: Area): void => {
      if (this.day && Number(area.height) > Number(old.height)) { this.reveal() }
    })
  }
}

const dayNumbers: number[] = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16,
  17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31]

@ComponentV2
struct CalendarMonth {
  @Require @Param month: number
  @Require @Param stats: FilmStatistics
  @Param selected: number = 0
  @Event choose: (d: number) => void = () => {}

  @Computed
  get length(): number { return daysInMonth(this.stats.selectedYear!, this.month) }

  private count(day: number): number { return this.stats.dayCounts[this.month + '-' + day] ?? 0 }

  build() {
    Row() {
      Text(this.month + '月').fontSize(11).fontColor(muted).width('33fp')
      ForEach(dayNumbers, (d: number) => {
        if (d <= this.length) {
          Stack() {
            Row().backgroundColor(this.count(d) ? accent : line).borderRadius(2)
              .width('100%').constraintSize({ maxWidth: 18 }).aspectRatio(1)
              .opacity(this.count(d) ? heat(this.count(d)) : 1)
          }.layoutWeight(1).height(20).padding(1).borderRadius(3)
          .border({ color: d === this.selected ? accent : Color.Transparent, width: d === this.selected ? 1.5 : 0 })
          .id('day-' + this.month + '-' + d).accessibilityText(this.month + '月' + d + '日，' + this.count(d) + '场')
          .onClick((): void => this.choose(d))
        } else {
          Row().layoutWeight(1).height(20)
        }
      }, (d: number): string => String(d))
    }.width('100%')
  }
}
