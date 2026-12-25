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

export class TileLayout {
  columns: number
  wide: boolean
  gap: number
  tile: number
  ticketHeight: number
  splitPrice: boolean
  coverWidth: number
  tabWidth: number
  showAdmit: boolean
  scale: number

  constructor(span: number, tickets: boolean, fontScale: number) {
    this.scale = Math.max(1, fontScale)
    this.wide = span >= 600
    this.gap = tickets || this.wide ? 18 : 14
    const minimum = (tickets ? 380 : this.wide ? 150 : 104) * this.scale
    this.columns = Math.max(1, Math.floor((span - 32 + this.gap) / (minimum + this.gap)))
    this.tile = (span - 32 + this.gap) / this.columns - this.gap
    this.tabWidth = Math.max(48, Math.min(this.tile * 0.16, 64))
    this.coverWidth = Math.min(this.tile / 3, this.wide ? 131 : 120)
    const detailsWidth = this.tile - this.coverWidth - this.tabWidth - 24
    this.showAdmit = detailsWidth >= 191 * this.scale
    this.splitPrice = detailsWidth < 104 * this.scale
    this.ticketHeight = (this.wide ? 196 : 188) + 143 * (this.scale - 1) + (this.splitPrice ? 22 * this.scale : 0)
  }
}

export class HomeFeed extends TileLayout {
  rows: FeedRow[] = []
  headers: Map<number, number> = new Map<number, number>()
  index: Map<string, number> = new Map<string, number>()
  marks: MonthMark[] = []

  constructor(data: Library, span: number, tickets: boolean, fontScale: number) {
    super(span, tickets, fontScale)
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
