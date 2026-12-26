import { FrameCallback, LengthMetrics, UIContext } from '@kit.ArkUI'
import { Library, YearBlock } from './Library'

export interface FeedRow {
  key: string
  section: YearBlock
  ids: string[]
  first: boolean
}

export interface MonthMark {
  year: number
  month: number
  row: number
  target: number
}

export interface PosterColumns {
  compact: number
  wide: number
}

// 同一场次在另一种列数下可能排在行中。只在用户滚动后换锚点，重排本身不改变它。
export class GridAnchor extends FrameCallback {
  first: number = 0
  id: string = ''
  private y: number = 0
  private moved: boolean = false
  private pending: number = -1
  private offset: number = 0
  private scroller: Scroller

  constructor(scroller: Scroller) {
    super()
    this.scroller = scroller
  }

  track(state: ScrollState): void {
    if (state !== ScrollState.Idle) {
      this.moved = true
      this.pending = -1
    }
  }

  save(id: string, y: number = 0): void {
    this.id = id
    this.y = y
    this.pending = -1
    this.moved = false
  }

  settle(id: string, row: number = this.first): void {
    if (!this.moved) { return }
    try {
      this.save(id, id ? this.scroller.getItemRect(row).y : 0)
    } catch {
      // 搜索结果已被新查询替换，列表不再挂载。
      this.save('')
    }
  }

  restore(ui: UIContext, row: number, grid: TileLayout, top: number = 0): void {
    if (!this.id || row < 0) { return }
    // 等新列数的虚拟行挂载后再定位，避免在 List 重建中滚动。
    if (this.pending < 0) { ui.postFrameCallback(this) }
    this.pending = row
    this.offset = Math.max(this.y, top + 44 - grid.coverHeight)
  }

  onFrame(): void {
    if (this.pending < 0) { return }
    this.scroller.scrollToIndex(this.pending, false, ScrollAlign.START, { extraOffset: LengthMetrics.vp(-this.offset) })
    this.pending = -1
  }
}

export class TileLayout {
  columns: number
  wide: boolean
  margin: number
  automatic: number
  preferred: number
  limit: number
  gap: number
  tile: number
  ticketHeight: number
  splitPrice: boolean
  coverWidth: number
  coverHeight: number
  tabWidth: number
  showAdmit: boolean
  scale: number

  constructor(span: number, tickets: boolean, fontScale: number, choices: PosterColumns) {
    this.scale = Math.max(1, fontScale)
    this.wide = span >= 600
    this.margin = span < 320 ? 10 : 16
    this.gap = span < 320 ? 10 : tickets || this.wide ? 18 : 14
    const content = span - 2 * this.margin
    const capacity = (minimum: number): number =>
      Math.max(1, Math.floor((content + this.gap) / (minimum * this.scale + this.gap)))
    // 屏幕偏好跟随可用宽度，字号只影响本次能放下的列数。
    this.preferred = this.wide ? choices.wide : choices.compact
    this.limit = capacity(this.wide ? 84 : 70)
    this.automatic = span < 200 * this.scale ? 1 : span < 320 * this.scale ? 2 :
      span < 600 * this.scale ? 3 : Math.max(4, capacity(150))
    if (tickets) {
      this.columns = content < 600 * this.scale + this.gap ? 1 : Math.max(2, capacity(380))
    } else {
      this.columns = this.preferred ? Math.min(this.preferred, this.limit) : this.automatic
    }
    this.tile = (content + this.gap) / this.columns - this.gap
    this.tabWidth = Math.max(48, Math.min(this.tile * 0.16, 64))
    this.coverWidth = Math.min(this.tile / 3, this.wide ? 131 : 120)
    const detailsWidth = this.tile - this.coverWidth - this.tabWidth - 24
    this.showAdmit = detailsWidth >= 191 * this.scale
    this.splitPrice = detailsWidth < 104 * this.scale
    this.ticketHeight = (this.wide ? 196 : 188) + 143 * (this.scale - 1) + (this.splitPrice ? 22 * this.scale : 0)
    this.coverHeight = tickets ? this.ticketHeight : this.tile * 1.5
  }
}

export class HomeFeed extends TileLayout {
  rows: FeedRow[] = []
  headers: Map<number, number> = new Map<number, number>()
  index: Map<string, number> = new Map<string, number>()
  marks: MonthMark[] = []

  constructor(data: Library, span: number, tickets: boolean, fontScale: number, choices: PosterColumns) {
    super(span, tickets, fontScale, choices)
    for (const section of data.sections) {
      // 第 0 行是刊头和推荐。
      const head = this.rows.length + 1
      this.headers.set(section.year, head)
      this.rows.push({ key: 'year-' + section.year, section: section, ids: [], first: false })
      const months = new Set<number>()
      const end = section.start + section.count
      for (let i = section.start; i < end; i += this.columns) {
        const row = this.rows.length + 1
        const films = data.items.slice(i, Math.min(i + this.columns, end))
        this.rows.push({ key: (tickets ? 't-' : 'w-') + this.columns + '-' + films[0].record.id, section: section, ids: films.map(film => film.record.id), first: i === section.start })
        for (const film of films) {
          this.index.set(film.record.id, row)
          if (film.month > 0 && film.month <= 12 && !months.has(film.month)) {
            const target = !this.marks.length ? 0 : months.size === 0 ? head : row
            this.marks.push({ year: section.year, month: film.month, row: row, target: target })
            months.add(film.month)
          }
        }
      }
    }
  }

  nearest(fraction: number): MonthMark {
    if (fraction <= 0) { return this.marks[0] }
    if (fraction >= 1) { return this.marks[this.marks.length - 1] }
    const row = 1 + (this.rows.length - 1) * fraction
    let nearest = this.marks[0]
    for (const mark of this.marks) {
      if (Math.abs(mark.row - row) < Math.abs(nearest.row - row)) { nearest = mark }
    }
    return nearest
  }
}
