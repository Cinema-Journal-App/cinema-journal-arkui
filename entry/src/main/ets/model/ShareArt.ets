import { fileIo } from '@kit.CoreFileKit'
import { LengthMetricsUnit } from '@kit.ArkUI'
import { image } from '@kit.ImageKit'
import { Film, RecordCustomField } from './Library'
import { changeLabel, CinemaRank, daysInMonth, FilmStatistics, FormatPart, heat, period, Rewatch, rgb } from './Statistics'

export enum CardLayout { Portrait, Landscape, Annual }

export interface ReportArt {
  film?: Film
  stats?: FilmStatistics
  costs: string[]
  today: string
  photos: string[]
  fields?: RecordCustomField[]
}

interface WrappedField {
  name: string[]
  value: string[]
}

export interface ShareImage {
  path: string
  height: number
  variant: CardLayout
}

export interface ArtPhoto {
  image: image.PixelMap
  width: number
  height: number
}

export async function picture(src: image.ImageSource, width: number): Promise<ArtPhoto> {
  try {
    const info = await src.getImageInfo()
    const height = Math.max(1, Math.round(info.size.height / info.size.width * width))
    const bitmap = await src.createPixelMap({ desiredSize: { width: width, height: height } })
    return { image: bitmap, width: width, height: height }
  } finally { await src.release() }
}

export async function cover(uri: string): Promise<ArtPhoto | undefined> {
  try {
    const f = await fileIo.open(uri, fileIo.OpenMode.READ_ONLY)
    try { return await picture(image.createImageSource(f.fd), 500) }
    finally { await fileIo.close(f) }
  } catch { return undefined }
}

const digits: string = 'monospace'
const serif: string = 'serif'
const body: string = 'sans-serif'

function context(width: number, height: number): OffscreenCanvasRenderingContext2D {
  return new OffscreenCanvasRenderingContext2D(width, height, new RenderingContextSettings(true), LengthMetricsUnit.PX)
}

export class CardArt {
  private ctx: OffscreenCanvasRenderingContext2D = context(4, 4)
  private bg: string
  private paper: string
  private tile: string
  private ink: string
  private muted: string
  private accent: string
  private line: string
  private faint: string
  height: number = 0

  private input: ReportArt
  private dark: boolean
  private photos: ArtPhoto[]
  private marks: (ArtPhoto | undefined)[]

  constructor(input: ReportArt, dark: boolean, photos: ArtPhoto[], marks: (ArtPhoto | undefined)[]) {
    this.input = input
    this.dark = dark
    this.photos = photos
    this.marks = marks
    this.bg = dark ? '#0D0C0B' : '#EAE3D7'
    this.paper = dark ? '#1A1816' : '#FFFDF8'
    this.tile = dark ? '#24211E' : '#F4EFE6'
    this.ink = dark ? '#F4F1EA' : '#1C1917'
    this.muted = dark ? '#A8A29E' : '#78716C'
    this.accent = dark ? '#F59E0B' : '#B45309'
    this.line = '#1A' + this.ink.slice(1)
    this.faint = '#12' + this.ink.slice(1)
  }

  private brand(hex: string): string {
    if (this.dark) { return hex }
    let value: string = '#'
    for (let i = 1; i < 7; i += 2) {
      value += Math.round(parseInt(hex.slice(i, i + 2), 16) * .66).toString(16).padStart(2, '0')
    }
    return value
  }

  private rounded(x: number, y: number, w: number, h: number, r: number): void {
    const c = this.ctx
    c.beginPath()
    c.moveTo(x + r, y)
    c.arcTo(x + w, y, x + w, y + h, r)
    c.arcTo(x + w, y + h, x, y + h, r)
    c.arcTo(x, y + h, x, y, r)
    c.arcTo(x, y, x + w, y, r)
    c.closePath()
  }

  private box(x: number, y: number, w: number, h: number, r: number, color: string, shadow: number = 0): void {
    const c = this.ctx
    c.save()
    c.fillStyle = color
    if (shadow) {
      c.shadowBlur = shadow * 2
      c.shadowOffsetY = shadow / 2
      c.shadowColor = this.dark ? '#72000000' : '#32271D12'
    }
    if (r) {
      this.rounded(x, y, w, h, r)
      c.fill()
    } else { c.fillRect(x, y, w, h) }
    c.restore()
  }

  private rule(x: number, y: number, end: number, bottom: number, dashed: boolean = false): void {
    const c = this.ctx
    c.save()
    c.strokeStyle = dashed ? '#47' + this.ink.slice(1) : this.line
    c.lineWidth = .9
    if (dashed) { c.setLineDash([4, 5]) }
    c.beginPath()
    c.moveTo(x, y)
    c.lineTo(end, bottom)
    c.stroke()
    c.restore()
  }

  private font(size: number, face: string = body, weight: boolean = false, spacing: number = 0): void {
    this.ctx.font = (weight ? 'bold ' : '') + size + 'px ' + face
    this.ctx.letterSpacing = spacing + 'px'
  }

  private fit(val: string, width: number): string {
    const c = this.ctx
    if (c.measureText(val).width <= width) { return val }
    let hi = val.length
    let lo = 0
    while (hi - lo > 1) {
      const mid = Math.floor((lo + hi) / 2)
      if (c.measureText(val.slice(0, mid) + '…').width <= width) { lo = mid }
      else { hi = mid }
    }
    return val.slice(0, lo) + '…'
  }

  private text(val: string, x: number, top: number, size: number, color: string = this.ink, weight: boolean = false,
    face: string = body, width: number = 340, right: boolean = false, spacing: number = 0): void {
    this.font(size, face, weight, spacing)
    const c = this.ctx
    c.fillStyle = color
    c.textAlign = right ? 'right' : 'left'
    c.textBaseline = 'alphabetic'
    c.fillText(this.fit(val.replace(/\n/g, ' '), width), x, top + .9 * size)
  }

  private wrap(value: string, width: number, size: number = 14, bold: boolean = false): string[] {
    this.font(size, body, bold)
    const result: string[] = []
    for (const p of value.split('\n')) {
      let row = ''
      for (const ch of Array.from(p)) {
        if (row && this.ctx.measureText(row + ch).width > width) {
          result.push(row)
          row = ''
        }
        row += ch
      }
      result.push(row)
    }
    return result
  }

  private photo(photo: ArtPhoto, x: number, y: number, w: number, h: number, r: number): void {
    const c = this.ctx
    const ratio = Math.max(w / photo.width, h / photo.height)
    const dw = photo.width * ratio
    const dh = photo.height * ratio
    c.save()
    if (r) { this.rounded(x, y, w, h, r) }
    else { c.beginPath(); c.rect(x, y, w, h) }
    c.clip()
    c.drawImage(photo.image, x + (w - dw) / 2, y + (h - dh) / 2, dw, dh)
    c.restore()
  }

  private logo(index: number, group: string, x: number, y: number): void {
    const art = this.marks[index]
    if (art) { this.photo(art, x, y, 22, 22, 5) }
    else {
      this.box(x, y, 22, 22, 5, '#827E4A')
      this.text(group.slice(0, 2), x + 3, y + 6.5, 8, '#FFFFFF', true, body, 17)
    }
  }

  private poster(f: Film, x: number, y: number, w: number, shadow: boolean): void {
    const c = this.ctx
    const h = 1.5 * w
    if (shadow) { this.box(x, y, w, h, 10, this.paper, 19) }
    if (this.photos.length) { this.photo(this.photos[0], x, y, w, h, 10) }
    else {
      const gradient = c.createLinearGradient(x, y, x, y + h)
      gradient.addColorStop(0, f.topColor)
      gradient.addColorStop(1, f.bottomColor)
      c.fillStyle = gradient
      this.rounded(x, y, w, h, 10)
      c.fill()
      const count = Math.max(f.posterText.replace(/\n/g, '').length, 1)
      const size = w * (f.vertical ? Math.min(.18, 1.16 / (count * 1.2)) : .125)
      const lines = this.wrap(f.posterText, w * .8, size, true)
      lines.slice(0, 6).forEach((row: string, i: number): void => {
        this.text(row, x + w * .108, y + w * .13 + i * size * 1.25, size, '#F2EFE9', true, body, w * .8)
      })
      this.text('影 见', x + w * .89, y + h - w * .18, w * .06, '#88FFFFFF', false, body, w * .4, true, 1)
    }
    c.strokeStyle = shadow ? '#48FFFFFF' : '#78' + this.accent.slice(1)
    c.lineWidth = .8
    this.rounded(x, y, w, h, 10)
    c.stroke()
  }

  private tags(f: Film, x: number, y: number): void {
    const c = this.ctx
    let left = x
    const captions = [f.print.category]
    if (f.record.special && f.record.special !== f.print.category) { captions.push(f.record.special) }
    captions.forEach((label: string, i: number): void => {
      const tint = i ? this.accent : this.brand(f.print.tint)
      this.font(10, body, true)
      const width = Math.min(c.measureText(label).width + 18, x + 320 - left)
      if (width < 25) { return }
      this.box(left, y, width, 20, 10, '#23' + tint.slice(1))
      c.strokeStyle = '#62' + tint.slice(1)
      c.lineWidth = .7
      this.rounded(left, y, width, 20, 10)
      c.stroke()
      this.text(label, left + 9, y + 4.4, 10, tint, true, body, width - 17)
      left += width + 6
    })
  }

  private barcode(num: string, x: number, y: number, width: number, h: number): void {
    let state = Number(num) * 2654435761 % 4294967296
    let left = x
    const c = this.ctx
    c.fillStyle = '#D9' + this.ink.slice(1)
    while (left < x + width) {
      state = (state * 1103515245 + 12345) % 4294967296
      const w = (2 + Math.floor(state / 4294967295 * 5)) * .6
      state = (state * 1103515245 + 12345) % 4294967296
      if (state / 4294967295 > .45) { c.fillRect(left, y, Math.min(w, x + width - left), h) }
      left += w + 1.2
    }
  }

  private page(height: number, wide: boolean = false): void {
    const unit = wide ? 2 : 3
    this.height = Math.round(height * unit)
    this.ctx = context(1200, this.height)
    const c = this.ctx
    c.save()
    c.scale(unit, unit)
    c.fillStyle = this.bg
    c.fillRect(0, 0, wide ? 600 : 400, height)
    const r = wide ? 18 : 20
    const w = wide ? 564 : 364
    this.box(18, 18, w, height - 36, r, this.paper, wide ? 0 : 17)
    this.rounded(18, 18, w, height - 36, r)
    c.strokeStyle = this.line
    c.lineWidth = 1
    c.stroke()
  }

  private tear(y: number): void {
    this.rule(34, y, 366, y, true)
    for (const x of [18, 382]) {
      this.ctx.fillStyle = this.bg
      this.ctx.beginPath()
      this.ctx.arc(x, y, 11, 0, Math.PI * 2)
      this.ctx.fill()
    }
  }

  private field(label: string, rows: string[], y: number, x: number = 40, font: string = body): void {
    this.text(label, x, y, 10, this.muted, true, body, 220, false, 1.6)
    rows.forEach((v: string, i: number): void => this.text(v, x, y + 15 + i * 17, 14, this.ink, false, font))
  }

  private portrait(f: Film): void {
    const r = f.record
    const title = this.wrap(r.title, 320, 24, true)
    const cinema = this.wrap(r.cinema || '—', r.cinema ? 290 : 320)
    const hall = this.wrap(r.hall || '—', 153)
    const seat = this.wrap(r.seat || '—', 153)
    const note: string[] = r.note ? this.wrap(r.note, 320) : []
    const dateY = 366 + (title.length - 1) * 30
    const cinemaY = dateY + 44
    const hallY = cinemaY + 51 + Math.max(0, cinema.length * 17 - 22) + (r.region ? 17 : 0)
    const priceY = hallY + 44 + (Math.max(hall.length, seat.length) - 1) * 17
    const details = (this.input.fields ?? []).map((field: RecordCustomField): WrappedField => {
      return { name: this.wrap(field.name, 320, 10, true), value: this.wrap(field.value, 320) }
    })
    let y = priceY + 44 + (note.length ? 27 + note.length * 17 : 0)
    const stub = y + 9 + details.reduce((total: number, field: WrappedField): number =>
      total + 12 + field.name.length * 15 + field.value.length * 17, 0)
    this.page(stub + 110)
    const c = this.ctx
    c.save()
    this.rounded(18, 18, 364, 292, 20)
    c.clip()
    const art = this.photos[0]
    if (art) {
      this.photo(art, 18, 18, 364, 244, 0)
      this.box(18, 18, 364, 244, 0, '#C0000000')
    } else {
      const tint = c.createLinearGradient(18, 18, 382, 262)
      tint.addColorStop(0, this.tile)
      tint.addColorStop(1, this.paper)
      c.fillStyle = tint
      c.fillRect(18, 18, 364, 244)
    }
    c.restore()
    this.text('影见 · ADMIT ONE', 38, 35, 10, art ? '#F59E0B' : this.accent, true, body, 220, false, 2)
    this.text('No.' + f.ticketNumber, 362, 35, 10, art ? '#FFFFFF' : this.muted, false, digits, 100, true)
    this.poster(f, 138, 60, 124, true)
    title.forEach((str: string, i: number): void => this.text(str, 40, 282 + i * 30, 24, this.ink, true, body, 320))
    this.tags(f, 40, dateY - 49)
    this.rule(40, dateY - 15, 360, dateY - 15)
    this.field('日期', [f.fullDate], dateY, 40, digits)
    this.text('影院', 40, cinemaY, 10, this.muted, true, body, 220, false, 1.6)
    if (r.cinema) { this.logo(0, r.cinema, 40, cinemaY + 16) }
    cinema.forEach((row: string, i: number): void => this.text(row, r.cinema ? 70 : 40, cinemaY + 19 + i * 17, 14))
    if (r.region) { this.text(r.region, 40, hallY - 26, 11, this.muted) }
    this.field('影厅', hall, hallY)
    this.field('座位', seat, hallY, 207)
    this.field('票价', [f.priceLabel], priceY, 40, digits)
    if (note.length) { this.field('备注', note, priceY + 44) }
    for (const field of details) {
      for (const row of field.name) {
        this.text(row, 40, y, 10, this.muted, true)
        y += 15
      }
      for (const row of field.value) {
        this.text(row, 40, y, 14)
        y += 17
      }
      y += 12
    }
    this.tear(stub)
    this.barcode(f.ticketNumber, 40, stub + 21, 140, 32)
    this.text('NO.' + f.ticketNumber, 40, stub + 59, 10, this.muted, false, digits, 150, false, 2)
    const num = f.ordinal.toString()
    this.font(34, serif)
    const size = Math.min(34, 34 * 104 / c.measureText(num).width)
    this.font(size, serif)
    this.text('第', 329 - c.measureText(num).width, stub + 40, 11, this.muted)
    this.text(num, 346, stub + 51 - size * .9, size, this.ink, false, serif, 109, true)
    this.text('部', 360, stub + 40, 11, this.muted, false, body, 22, true)
    this.text(f.viewingYear + ' 年第 ' + f.yearOrdinal + ' 部', 360, stub + 61, 11, this.muted, false, body, 169, true)
  }

  private landscape(f: Film): void {
    this.font(11)
    const fields = this.input.fields ?? []
    const labelWidth = Math.min(96, fields.reduce((width: number, field: RecordCustomField): number =>
      Math.max(width, this.ctx.measureText(field.name).width), 26))
    const details = fields.map((field: RecordCustomField): WrappedField => {
      return { name: this.wrap(field.name, labelWidth, 11), value: this.wrap(field.value, 316 - labelWidth, 12.5) }
    })
    const extra = details.reduce((total: number, field: WrappedField): number =>
      total + 5 + Math.max(field.name.length, field.value.length) * 16, 0)
    this.page(315 + extra, true)
    const r = f.record
    this.poster(f, 40, 46.5 + extra / 2, 148, false)
    this.rule(210, 34, 210, 281 + extra, true)
    this.text('影见 · CINEMA JOURNAL', 232, 37, 10, this.accent, true, body, 230, false, 2.2)
    this.text('第 ' + f.ordinal + ' 部', 560, 37, 11, this.muted, false, digits, 104, true)
    const title = this.wrap(r.title, 328, 22, true)
    title.slice(0, 2).forEach((row: string, i: number): void => {
      this.text(row + (i === 1 && title.length > 2 ? '…' : ''), 232, 61 + 25 * i, 22, this.ink, true, body, 328)
    })
    this.tags(f, 232, title.length > 1 ? 122 : 98)
    const labels = ['日期', '影院', '影厅', '票价']
    const values = [f.fullDate, r.cinema, [r.hall, r.seat].filter((s: string): boolean => s.length > 0).join(' · '), f.priceLabel]
    values.forEach((val: string, i: number): void => {
      const top = 157 + i * 21
      this.text(labels[i], 232, top, 11, this.muted)
      this.text(val || '—', 270, top - 1, 12.5, this.ink, false, i === 0 || i === 3 ? digits : body, 290)
    })
    let y = 241
    for (const field of details) {
      field.name.forEach((row: string, i: number): void => this.text(row, 232, y + i * 16, 11, this.muted))
      field.value.forEach((row: string, i: number): void => this.text(row, 244 + labelWidth, y - 1 + i * 16, 12.5))
      y += 5 + Math.max(field.name.length, field.value.length) * 16
    }
    this.rule(232, 246 + extra, 560, 246 + extra, true)
    this.barcode(f.ticketNumber, 232, 256 + extra, 112, 22)
    this.text('NO.' + f.ticketNumber, 354, 262 + extra, 10, this.muted, false, digits)
    if (r.note) { this.text(r.note, 560, 261 + extra, 11, this.accent, false, body, 116, true) }
  }

  private cell(x: number, y: number, n: number): void {
    const color = n ? '#' + Math.round(255 * heat(n)).toString(16) + this.accent.slice(1) : this.faint
    this.box(x, y, 7.2, 7.2, 1.8, color)
  }

  private annual(s: FilmStatistics): void {
    const yr = s.selectedYear!
    const formats = s.formats.slice(0, 5)
    const cinemas = s.topCinemas.slice(0, 3)
    const repeats = s.rewatched.slice(0, 5)
    const costs = this.input.costs
    const formatTop = 313 + (s.yoy ? 53 : 0)
    const calendar = formatTop + (formats.length ? 60 + formats.length * 22 : 0)
    const ranks = calendar + 262
    const second = ranks + (cinemas.length ? 58 + cinemas.length * 30 : 0)
    const wall = second + (repeats.length ? 38 + repeats.length * 23 : 0)
    const stub = wall + 1 / 3 + (this.photos.length ? 62 + Math.ceil(this.photos.length / 4) * 119 : 0)
    this.page(stub + 96)
    this.text('影见 · CINEMA JOURNAL', 40, 40, 10, this.accent, true, body, 207, false, 2)
    this.text('生成于 ' + this.input.today, 360, 40, 10, this.muted, false, digits, 122, true)
    this.text(yr.toString(), 40, 62, 44, this.ink, false, serif)
    this.text('年度观影报告', 151, 81, 22, this.ink, true)
    const labels = ['观影场次', '不同影片', '打卡影院', '累计花费']
    const values = [s.totalScreenings.toString(), s.uniqueFilms.toString(), s.uniqueCinemas.toString(), costs[0] ?? '—']
    for (let i = 0; i < 4; i++) {
      const x = 40 + i % 2 * 165
      const y = 133 + Math.floor(i / 2) * 85
      this.box(x, y, 155, i < 2 ? 68 : 76, 12, this.tile, 8)
      this.font(25, serif)
      const size = Math.min(25, 25 * 131 / this.ctx.measureText(values[i]).width)
      this.text(values[i], x + 12, y + 11, size, i === 0 ? this.accent : this.ink, false, serif, 133)
      this.text(labels[i], x + 12, y + 43, 10, this.muted)
      if (i === 3 && costs.length > 1) {
        this.text('另有 ' + costs.slice(1).join(' · '), x + 12, y + 57, 9, this.muted, false, body, 132)
      }
    }
    const yoy = s.yoy
    if (yoy) {
      this.box(40, 313, 320, 33, 10, this.tile)
      this.text(period(yoy), 51, 324, 10.5, this.muted, false, body, 136)
      this.text(yoy.count + ' vs ' + yoy.previousCount + ' 场', 190, 324, 11, this.ink, false, digits, 86)
      const tint = !yoy.countDelta ? this.muted : yoy.countDelta > 0 ?
        (this.dark ? '#4ADE80' : '#059669') : (this.dark ? '#FB7185' : '#E11D48')
      this.text(changeLabel(yoy.countDelta, yoy.countPercent), 350, 324, 11, tint, true, body, 71, true)
    }
    if (formats.length) {
      this.rule(40, formatTop, 360, formatTop)
      this.text('制式偏好', 40, formatTop + 20, 14, this.ink, true)
      formats.forEach((part: FormatPart, i: number): void => {
        const y = formatTop + 48 + i * 22
        this.text(part.category, 122, y, 11.5, this.muted, false, body, 82, true)
        this.box(130, y + 2, 198, 8, 4, this.line)
        this.box(130, y + 2, Math.max(6, 198 * part.count / formats[0].count), 8, 4, this.brand(rgb(part.colorHex)))
        this.text(part.count.toString(), 360, y, 11.5, this.ink, false, digits, 32, true)
      })
    }
    this.rule(40, calendar, 360, calendar)
    this.text('观影日历', 40, calendar + 20, 14, this.ink, true)
    this.text('共观影 ' + s.activeDays + ' 天', 360, calendar + 22, 11, this.muted, false, body, 133, true)
    for (let m = 1; m <= 12; m++) {
      const y = calendar + 49 + (m - 1) * 14.75
      this.text(m + '月', 68, y - 2, 10, this.muted, false, digits, 28, true)
      const days = daysInMonth(yr, m)
      for (let d = 1; d <= days; d++) { this.cell(75 + (d - 1) * 9.2, y, s.dayCounts[m + '-' + d] ?? 0) }
    }
    this.text('少', 298, calendar + 229, 10, this.muted)
    for (let n = 0; n < 4; n++) { this.cell(312 + n * 9.4, calendar + 231, n) }
    this.text('多', 350, calendar + 229, 10, this.muted)
    if (cinemas.length || repeats.length) { this.rule(40, ranks, 360, ranks) }
    if (cinemas.length) {
      this.text('常去影院', 40, ranks + 20, 14, this.ink, true)
      cinemas.forEach((rank: CinemaRank, i: number): void => {
        const y = ranks + 47 + i * 30
        this.logo(i, rank.chain || rank.name, 40, y)
        const sameName = s.topCinemas.some((other: CinemaRank): boolean => other.name === rank.name && other.region !== rank.region)
        const label = sameName ? (rank.region || '未填城市') + ' · ' + rank.name : rank.name
        this.text(label, 70, y + 4, 12.5, this.ink, false, body, 244)
        this.text(rank.count + ' 场', 360, y + 5, 11.5, this.accent, false, digits, 45, true)
      })
    }
    if (repeats.length) {
      const top = second + (cinemas.length ? 0 : 16)
      this.text('二刷影片', 40, top, 14, this.ink, true)
      repeats.forEach((r: Rewatch, i: number): void => {
        this.text(r.title, 40, top + 26 + i * 23, 12.5, this.ink, false, body, 274)
        this.text('×' + r.count, 360, top + 26 + i * 23, 11.5, this.accent, false, digits, 45, true)
      })
    }
    if (this.photos.length) {
      this.rule(40, wall, 360, wall)
      this.text('这一年看过的', 40, wall + 20, 14, this.ink, true)
      this.photos.forEach((image: ArtPhoto, i: number): void => {
        this.photo(image, 40 + i % 4 * 82, wall + 48 + Math.floor(i / 4) * 119, 74, 111, 6)
      })
    }
    this.tear(stub)
    this.barcode(yr.toString(), 40, stub + 25, 118, 28)
    this.text('NO.' + yr, 170, stub + 33, 10.5, this.muted, false, digits)
    this.text('影见 · 每一次影院之旅', 360, stub + 33, 10.5, this.muted, false, body, 128, true)
  }

  render(layout: CardLayout): image.PixelMap {
    if (layout === CardLayout.Annual) { this.annual(this.input.stats!) }
    else if (layout === CardLayout.Landscape) { this.landscape(this.input.film!) }
    else { this.portrait(this.input.film!) }
    this.ctx.restore()
    return this.ctx.getPixelMap(0, 0, 1200, this.height)
  }
}
