import { Journal } from '../model/Journal'
import { changeLabel, Comparison, FilmStatistics, rgb, TrendPoint } from '../model/Statistics'
import { accent, amber, Chevron, iconColor, ink, line, mono, muted, serif, surface, themeColor } from './Design'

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
  @Param full: boolean = false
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
          Text(i.item).fontSize(this.full ? 14 : 12.5).maxLines(1).maxFontScale(this.full ? 1.35 : 1.6)
            .layoutWeight(this.full ? 1 : 0).textAlign(TextAlign.Center).fontColor(ink).fontWeight(i.index === this.choice ? FontWeight.Bold : FontWeight.Medium)
            .padding({ left: this.full ? 1 : 13, right: this.full ? 1 : 13, top: this.full ? 9 : 6, bottom: this.full ? 9 : 6 }).accessibilitySelected(i.index === this.choice)
            .onAreaChange((old: Area, area: Area): void => {
              if (old.width !== area.width || old.height !== area.height || old.position.x !== area.position.x) {
                this.segments[i.index!] = area
              }
            })
            .id(this.tag + '-' + i.index).onClick((): void => this.select(i.index!))
        }).key((label: string): string => label)
      }.width(this.full ? '100%' : undefined)
    }.backgroundColor(line).padding(3).borderRadius(24)
  }
}

function pointLabel(p: TrendPoint): string { return p.year ? p.year + ' 年' : p.month + ' 月' }

@ComponentV2
export struct TrendChart {
  @Require @Param points: TrendPoint[]
  @Require @Param caption: string
  @Param distribution: boolean = false
  @Param compact: boolean = false
  @Param spend: boolean = false
  @Param reduced: boolean = false
  @Param fontScale: number = 1
  @Event changeMetric: (s: boolean) => void = () => {}
  @Event scan: (active: boolean) => void = () => {}
  @Event inspect: (point: TrendPoint) => void = () => {}
  @Local scanning: boolean = false
  @Local selected: number = -1
  @Local span: number = 0
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true))
  private ready: boolean = false

  @Computed
  get name(): string { return this.distribution ? 'monthly' : 'trend' }

  @Computed
  get readout(): string {
    const p = this.points[this.selected]
    if (p) {
      return pointLabel(p) + ' · ' + p.count + ' 场' +
        (!this.distribution && p.cnySpend ? ' · ¥' + Math.round(p.cnySpend) : '')
    }
    if (!this.points.length) { return '' }
    if (this.spend) {
      const sum = this.points.reduce((n: number, v: TrendPoint): number => n + v.cnySpend, 0)
      return '人民币票价累计 ¥' + Math.round(sum)
    }
    const peak = this.points.reduce((best: TrendPoint, v: TrendPoint): TrendPoint => v.count > best.count ? v : best)
    return this.distribution ? '最多 ' + peak.month + ' 月（' + peak.count + ' 场）' :
      '峰值 ' + pointLabel(peak) + ' · ' + peak.count + ' 场'
  }

  @Computed
  get step(): number {
    const needed = this.points[0]?.year ? 29 : 18
    return Math.max(1, Math.ceil(this.points.length * needed * this.fontScale / Math.max(1, this.span - 34)))
  }

  private scrub(x: number): void {
    const i = Math.floor((x - 34) * this.points.length / Math.max(1, this.span - 34))
    const next = Math.min(this.points.length - 1, Math.max(0, i))
    if (next !== this.selected) {
      this.selected = next
    }
  }

  private release(): void {
    if (!this.scanning) { return }
    this.scanning = false
    this.selected = -1
    this.scan(false)
  }

  aboutToDisappear(): void { this.release() }

  @Monitor('spend')
  onMetricChanged(): void {
    if (this.selected >= 0) { this.selected = -1 }
  }

  @Monitor('spend', 'points', 'selected', 'span')
  paint(): void {
    if (!this.ready || this.span < 40 || !this.points.length) { return }
    const ctx = this.ctx
    const dark = (themeColor(this.getUIContext(), ink) & 255) > 128
    const color = this.distribution ? (dark ? '#A68AFF' : '#7743ED') :
      this.spend ? (dark ? '#4CDDB1' : '#00897C') : rgb(themeColor(this.getUIContext(), amber))
    const width = this.span - 34
    const h = this.compact ? 118 : 182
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
      ctx.globalAlpha = this.selected < 0 || this.selected === i ? 1 : .32
      if (this.spend) {
        if (values[i] > 0 || i === this.selected) {
          ctx.beginPath()
          ctx.arc(x, y[i], i === this.selected ? 5 : 3, 0, 2 * Math.PI)
          ctx.fill()
        }
      } else if (values[i] > 0) {
        const w = Math.min(34, unit * .62)
        const r = Math.min(4, w / 3, (h + 8 - y[i]) / 2)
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
    if (this.selected >= 0) {
      const x = 34 + unit * (this.selected + .5)
      ctx.setLineDash([4, 3])
      ctx.globalAlpha = .65
      ctx.lineWidth = 1.4
      ctx.strokeStyle = rgb(themeColor(this.getUIContext(), ink))
      ctx.beginPath()
      ctx.moveTo(x, 8)
      ctx.lineTo(x, 8 + h)
      ctx.stroke()
      ctx.globalAlpha = 1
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
      }.width('100%').constraintSize({ minHeight: 34 })
      Row({ space: 5 }) {
        Text(this.readout).fontSize(12).fontColor(this.selected < 0 ? muted : ink).layoutWeight(1).id(this.name + '-value')
        if (this.selected < 0) {
          Text('点按或长按扫查').fontSize(10).fontColor(muted)
        } else if (!this.scanning) {
          if (!this.distribution && this.points[this.selected]?.count > 0) {
            Text(this.points[this.selected].year ? '查看该年 ›' : '看月历 ›').fontSize(12).fontColor(accent)
              .padding({ top: 9, bottom: 9 }).id('trendInspect').onClick((): void => this.inspect(this.points[this.selected]))
          }
          Button('×', { type: ButtonType.Circle }).width(32).height(32).padding(0).fontSize(21)
            .fontColor(ink).backgroundColor(line).accessibilityText('取消选中').id(this.name + '-clear')
            .onClick((): void => { this.selected = -1 })
        }
      }.width('100%').constraintSize({ minHeight: 38 })
      Stack({ alignContent: Alignment.TopStart }) {
        Canvas(this.ctx).width('100%').height(this.compact ? 134 : 198)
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
      }.width('100%').height((this.compact ? 134 : 198) + this.fontScale * 14)
      // 长按识别成功才接管后续位移；不监听 LongPressGesture.onActionCancel（手指拖离初始位置会触发 cancel），统一由 Touch Up/Cancel 退出，避免扫查中途闪断。
      .gesture(LongPressGesture({ duration: 220, repeat: false }).onAction((e: GestureEvent): void => {
        if (!e.fingerList.length) { return }
        this.scanning = true
        this.scan(true)
        this.scrub(e.fingerList[0].localX)
      }))
      .onTouch((e: TouchEvent): void => {
        if (!this.scanning) { return }
        if (e.type === TouchType.Move && e.touches.length) { this.scrub(e.touches[0].x) }
        if (e.type === TouchType.Up || e.type === TouchType.Cancel) { this.release() }
      })
      if (this.spend) { Text('花费趋势仅统计人民币票价').fontColor(muted).fontSize(11) }
    }.alignItems(HorizontalAlign.Start).graphCard().id(this.name)
  }
}

@ComponentV2
export struct DeltaPill {
  @Require @Param delta: number
  @Require @Param percent: number | null
  @Param prefix: string = ''

  build() {
    Text(changeLabel(this.delta, this.percent, this.prefix)).fontSize(11).fontWeight(600)
      .fontColor(this.delta > 0 ? '#14966C' : this.delta < 0 ? '#E45248' : muted)
      .backgroundColor(this.delta > 0 ? '#190FAD76' : this.delta < 0 ? '#19E45248' : line)
      .padding({ left: 7, right: 7, top: 4, bottom: 4 }).borderRadius(18)
  }
}

@ComponentV2
struct CompareYears {
  @Require @Param comparison: Comparison

  @Builder
  pair(label: string, now: number, last: number, delta: number, percent: number | null, prefix: string) {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        Text(label).fontColor(muted).fontSize(12)
        Text(prefix + Math.round(now)).fontFamily(mono).fontWeight(600).fontSize(16).fontColor(ink).layoutWeight(1)
        DeltaPill({ delta: delta, percent: percent, prefix: prefix })
      }.width('100%')
      Row().width(100 * now / Math.max(1, now, last) + '%').height(8).borderRadius(5)
        .backgroundColor(prefix ? '#149B87' : amber)
      Row().width(100 * last / Math.max(1, now, last) + '%').height(6).borderRadius(5).backgroundColor(muted).opacity(.45)
      Text(this.comparison.previousYear + ' 年同期  ' + prefix + Math.round(last)).fontSize(11).fontColor(muted)
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  build() {
    Column({ space: 14 }) {
      Text('同期对比 · 1–' + this.comparison.maxMonth + ' 月').fontSize(15).fontWeight(600).fontColor(ink)
      this.pair('场次', this.comparison.count, this.comparison.previousCount, this.comparison.countDelta,
        this.comparison.countPercent, '')
      if (this.comparison.previousCNYSpend || this.comparison.cnySpend) {
        this.pair('人民币花费', this.comparison.cnySpend, this.comparison.previousCNYSpend,
          this.comparison.spendDelta, this.comparison.spendPercent, '¥')
      }
    }.alignItems(HorizontalAlign.Start).graphCard().id('yoy')
  }
}

@ComponentV2
export struct StatsTrend {
  @Require @Param stats: FilmStatistics
  @Require @Param journal: Journal
  @Require @Param wide: boolean
  @Require @Param fontScale: number
  @Require @Param spend: boolean
  @Param scanning: boolean = false
  @Event changeMetric: (s: boolean) => void = () => {}
  @Event scan: (active: boolean) => void = () => {}
  @Event choose: (year: number) => void = () => {}
  @Event calendar: (month: number, day: number) => void = () => {}

  @Computed
  get peak(): TrendPoint {
    return this.stats.yearlyTrend.reduce((a: TrendPoint, b: TrendPoint): TrendPoint => a.count > b.count ? a : b)
  }

  @Computed
  get favorite(): string {
    const counts = this.stats.weekdayCounts ?? []
    const n = Math.max(0, ...counts)
    return n ? '最爱周' + '日一二三四五六'.charAt(counts.indexOf(n)) + ' · ' + n + ' 场' : '暂无完整日期'
  }

  @Builder
  mainChart() {
    TrendChart({ points: this.stats.selectedYear ? this.stats.monthlyTrend : this.stats.yearlyTrend,
      caption: this.stats.selectedYear ? this.stats.selectedYear + ' 年各月节律' : '年度观影节律',
      spend: this.spend, fontScale: this.fontScale, reduced: this.journal.motionReduced,
      changeMetric: this.changeMetric, scan: this.scan, inspect: (point: TrendPoint): void => {
        if (point.year) { this.choose(point.year) } else if (point.month) { this.calendar(point.month, 0) }
      } })
  }

  @Builder
  secondary() {
    if (this.stats.yoy) {
      CompareYears({ comparison: this.stats.yoy })
    } else if (!this.stats.selectedYear) {
      TrendChart({ points: this.stats.monthlyTrend, caption: '历年月份偏好', distribution: true, compact: !this.wide,
        fontScale: this.fontScale, scan: this.scan })
    }
  }

  @Builder
  tile(title: string, detail: string, note: string, icon: Resource, link: string) {
    Column({ space: 6 }) {
      Row({ space: 5 }) {
        Image(icon).width(15).height(15).colorFilter(iconColor(this.getUIContext(), accent))
        Text(title).fontSize(12).fontColor(muted).layoutWeight(1)
        if (link) { Chevron({ side: 10 }) }
      }.width('100%')
      Text(detail).fontFamily(serif).fontSize(24).fontColor(ink).fontWeight(600)
      Text(note).fontSize(11).fontColor(muted)
    }.alignItems(HorizontalAlign.Start).graphCard().layoutWeight(1).accessibilityGroup(true)
    .id('sketch-' + title).onClick((): void => {
      const day = this.stats.busiestDay
      if (link === 'year') { this.choose(this.peak.year!) }
      else if (link === 'day' && day) { this.calendar(day.month, day.day) }
      else if (link) { this.journal.panel(link) }
    })
  }

  @Builder
  days() {
    this.tile('观影活跃日', (this.stats.uniqueViewingDays ?? this.stats.activeDays) + ' 天',
      this.stats.selectedYear ? this.stats.selectedYear + ' 年' : '横跨 ' + this.stats.yearlyTrend.length + ' 个观影年份',
      $r('app.media.action_table'), '')
    if (!this.stats.selectedYear) {
      this.tile('最忙年份', this.peak.year + ' 年', this.peak.count + ' 场', $r('app.media.action_film'), 'year')
    } else if (this.stats.busiestDay) {
      this.tile('单日最高', this.stats.busiestDay.count + ' 场', this.stats.busiestDay.month + ' 月 ' +
        this.stats.busiestDay.day + ' 日', $r('app.media.action_ticket'), 'day')
    } else {
      this.tile('单日最高', '—', '暂无完整日期', $r('app.media.action_ticket'), '')
    }
  }

  @Builder
  habits() {
    this.tile('周末观影', this.stats.datedCount ? Math.round(100 * (this.stats.weekendCount ?? 0) /
      this.stats.datedCount) + '%' : '—', this.favorite, $r('app.media.action_screen'), '')
    if (this.stats.uniqueRegions) {
      this.tile('观影地图', this.stats.uniqueRegions + ' 座', this.stats.uniqueCinemas + ' 家打卡影院',
        $r('app.media.action_map'), 'footprints')
    } else {
      this.tile('打卡影院', this.stats.uniqueCinemas + ' 家', '查看影院总览', $r('app.media.action_cinema'), 'cinemas')
    }
  }

  build() {
    Scroll() {
      Column({ space: 14 }) {
        if (this.wide && (!this.stats.selectedYear || this.stats.yoy)) {
          Row({ space: 16 }) {
            Column() { this.mainChart() }.layoutWeight(1)
            Column() { this.secondary() }.layoutWeight(1)
          }.width('100%').alignItems(VerticalAlign.Top)
        } else {
          this.mainChart()
          this.secondary()
        }
        Text('观影速写').fontColor(ink).fontSize(17).fontWeight(600).margin({ top: 6 })
        Row({ space: 10 }) {
          this.days()
          if (this.wide) { this.habits() }
        }.width('100%')
        if (!this.wide) { Row({ space: 10 }) { this.habits() }.width('100%') }
      }.width('100%').alignItems(HorizontalAlign.Start).padding({ left: 16, right: 16, top: 12, bottom: this.journal.insets.bottom + 44 })
    }.height('100%').width('100%').align(Alignment.Top).enableScrollInteraction(!this.scanning).scrollBar(BarState.Off).id('statsTrend')
  }
}
