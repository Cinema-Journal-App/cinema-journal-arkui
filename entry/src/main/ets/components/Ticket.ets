import { PathShape, UIContext, LengthMetrics } from '@kit.ArkUI'
import { Film, RecordCustomField } from '../model/Library'
import { accent, ink, mono, muted, serif, SmallLabel, surface } from './Design'
import { CompactTags, Poster, PrintBadge } from './Poster'
import { ticketCorner } from './TicketMotion'

function paperCut(ui: UIContext, width: number, height: number,
  side: 'card' | 'body' | 'stub' | 'vertical', tabWidth: number = 0): PathShape {
  const w = ui.vp2px(width)
  const h = ui.vp2px(height)
  const r = ui.vp2px(side === 'vertical' ? 20 : ticketCorner)
  const d = ui.vp2px(side === 'vertical' ? 11 : 9)
  const arc = `a${d} ${d} 0 0 0`
  const top = `H${w - r} Q${w} 0 ${w} ${r} `
  const bottom = `V${h - r} Q${w} ${h} ${w - r} ${h} `
  const left = `H${r} Q0 ${h} 0 ${h - r} `
  const start = `V${r} Q0 0 ${r} 0 Z`
  if (side === 'card') {
    const x = w - ui.vp2px(tabWidth)
    return new PathShape().commands(`M${r} 0 H${x - d} ${arc} ${2 * d} 0 ` + top + bottom +
      `H${x + d} ${arc} ${-2 * d} 0 ` + left + start)
  }
  if (side === 'body') {
    return new PathShape().commands(`M${r} 0 H${w - d} ${arc} ${d} ${d} V${h - d} ${arc} ${-d} ${d} ` + left + start)
  }
  if (side === 'stub') {
    return new PathShape().commands(`M${d} 0 ` + top + bottom + `H${d} ${arc} ${-d} ${-d} V${d} ${arc} ${d} ${-d} Z`)
  }
  const y = h - ui.vp2px(100)
  return new PathShape().commands(`M${r} 0 ` + top + `V${y - d} ${arc} 0 ${2 * d} ` +
    bottom + left + `V${y + d} ${arc} 0 ${-2 * d} ` + start)
}

function ticketShadow(tear: number = 0): ShadowOptions {
  const alpha = Math.round(0x24 * (1 - tear)).toString(16).padStart(2, '0')
  return { radius: 9, offsetY: 4, color: '#' + alpha + '000000' }
}

@ComponentV2
export struct Barcode {
  @Param bright: boolean = false
  @Require @Param digits: string
  @Param upright: boolean = false
  @Local private codeSize: SizeOptions = { width: 0, height: 0 }

  private bars(): string {
    const ui = this.getUIContext()
    const width = ui.vp2px(Number(this.codeSize.width))
    const height = ui.vp2px(Number(this.codeSize.height))
    const upright = this.upright
    const length = upright ? height : width
    const unit = ui.vp2px(upright ? 0.5 : 0.6)
    let state = (Number(this.digits) * 2654435761) % 4294967296
    let path = ''
    let x = 0
    while (x < length) {
      state = (state * 1103515245 + 12345) % 4294967296
      const w = (2 + Math.floor(state / 4294967295 * 5)) * unit
      state = (state * 1103515245 + 12345) % 4294967296
      if (state / 4294967295 > 0.45) {
        const end = Math.min(x + w, length)
        path += upright ? `M0 ${height - end} H${width} V${height - x} H0 Z` : `M${x} 0 H${end} V${height} H${x} Z`
      }
      x += w + unit * 2
    }
    return path
  }

  build() {
    Path().width('100%').height('100%').commands(this.bars())
      .fill(this.bright ? '#F4F1EA' : ink).strokeWidth(0).opacity(0.85)
      .onSizeChange((_old: SizeOptions, size: SizeOptions): void => { this.codeSize = size })
  }
}

@ComponentV2
export struct Perforation {
  @Param upright: boolean = false
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D()

  build() {
    Canvas(this.ctx).width('100%').height('100%').onReady((): void => {
      this.ctx.strokeStyle = '#6578716C'
      this.ctx.lineWidth = 1
      this.ctx.setLineDash([4, 5])
      this.ctx.beginPath()
      this.ctx.moveTo(this.upright ? 0.5 : 13, this.upright ? 13 : 0.5)
      this.ctx.lineTo(this.upright ? 0.5 : this.ctx.width - 13, this.upright ? this.ctx.height - 13 : 0.5)
      this.ctx.stroke()
    })
  }
}

@ComponentV2
export struct TicketCard {
  @Require @Param film: Film
  @Require @Param tall: number
  @Require @Param tileWidth: number
  @Require @Param coverWidth: number
  @Require @Param tabWidth: number
  @Param splitPrice: boolean = false
  @Param showAdmit: boolean = false

  @Require @Param marker: string
  @Require @Param lifted: boolean
  @Param tear: number = 0

  // 静止时整张票沿缺口投影，撕开后两片纸各自裁切和投影。
  @Computed
  get tearing(): boolean { return this.tear > 0 }

  build() {
    Row() {
      Row() {
        Poster({ film: this.film, posterWidth: this.coverWidth,
          posterHeight: this.tall, badgeAlpha: 1, corner: 0, lift: 0 }).id(this.marker).opacity(this.lifted ? 0 : 1)
        Column() {
          Row() {
            if (this.showAdmit) {
              SmallLabel({ caption: 'ADMIT ONE', tint: accent })
              Blank()
            }
            Text(this.film.fullDate.split(' ')[0]).fontFamily(mono).maxFontSize(11).minFontSize(8)
              .fontColor(muted).maxLines(1)
          }.width('100%')
          Text(this.film.record.title).fontSize($r('app.float.ticketTitle')).fontColor(ink).fontWeight(FontWeight.Bold)
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).margin({ top: 10 })
          Blank()
          if (this.film.record.cinema) {
            Text(this.film.record.cinema).fontSize(13).fontColor(ink).fontWeight(FontWeight.Medium).maxLines(1).lineHeight(16)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          if (this.film.placeLine) {
            Text(this.film.placeLine).fontSize(12).fontColor(muted).maxLines(1).ellipsisMode(EllipsisMode.CENTER)
              .textOverflow({ overflow: TextOverflow.Ellipsis }).margin({ top: 3 })
          }
          Row({ space: 10 }) {
            Row() { CompactTags({ film: this.film }) }.layoutWeight(1).clip(true)
            if (!this.splitPrice && this.film.record.price !== null) {
              Text(this.film.priceLabel).fontColor(ink).fontFamily(mono).fontSize(12).maxLines(1)
            }
          }.width('100%').margin({ top: 10 })
          if (this.splitPrice && this.film.record.price !== null) {
            Text(this.film.priceLabel).fontColor(ink).fontFamily(mono).fontSize(12).maxLines(1).margin({ top: 4 })
          }
        }.layoutWeight(1).height('100%').alignItems(HorizontalAlign.Start)
        .padding({ left: 12, right: 12, top: 14, bottom: 14 })
      }.width(this.tileWidth - this.tabWidth).height('100%').backgroundColor(surface)
      .clipShape(this.tearing ? paperCut(this.getUIContext(), this.tileWidth - this.tabWidth, this.tall, 'body') : undefined)
      .shadow(this.tearing ? ticketShadow(this.tear) : undefined)
      Stack({ alignContent: Alignment.Start }) {
        Perforation({ upright: true }).width(1).height('100%')
        Column() {
          Text('No.').fontFamily(mono).fontSize(9).fontColor(muted)
          Text(this.film.ordinal.toString()).fontFamily(serif).fontColor(ink)
            .maxLines(1).minFontSize(12).maxFontSize(26).margin({ left: 4, right: 4 })
          Blank()
          Barcode({ digits: this.film.ticketNumber, upright: true }).width(18).height(this.tall - 100)
        }.width(this.tabWidth).height('100%').padding({ top: 16, bottom: 16 })
      }.width(this.tabWidth).height('100%').backgroundColor(surface)
      .clipShape(this.tearing ? paperCut(this.getUIContext(), this.tabWidth, this.tall, 'stub') : undefined)
      .shadow(this.tearing ? ticketShadow() : undefined)
      .rotate({ angle: this.tear * 21, centerX: 0, centerY: '100%' })
      .translate({ x: this.tear * 60, y: this.tear * 32 })
      .opacity(1 - this.tear)
    }.width(this.tileWidth).height(this.tall)
    .clipShape(this.tearing ? undefined : paperCut(this.getUIContext(), this.tileWidth, this.tall, 'card', this.tabWidth))
    .shadow(this.tearing ? undefined : ticketShadow())
  }
}

@ComponentV2
struct TicketField {
  @Require @Param caption: string
  @Require @Param contentText: string
  @Param numeric: boolean = false
  @Param spoken: string = ''

  build() {
    Column({ space: 5 }) {
      SmallLabel({ caption: this.caption })
      Text(this.contentText || '—').fontSize($r('app.float.ticketField')).fontColor(ink)
        .fontWeight(FontWeight.Medium).fontFamily(this.numeric ? mono : 'HarmonyOS Sans')
    }.alignItems(HorizontalAlign.Start)
    .accessibilityGroup(true).accessibilityText(this.caption + '，' + (this.spoken || this.contentText || '未记录'))
  }
}

@ComponentV2
export struct TicketTags {
  @Require @Param film: Film
  @Param hall: boolean = false
  @Param onBlack: boolean = false

  build() {
    Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(4), cross: LengthMetrics.vp(4) } }) {
      if (this.hall) {
        PrintBadge({ caption: this.film.record.special ?? '', logoName: this.film.print.hallLogo,
          tint: this.film.print.hallColor, onBlack: this.onBlack,
          suffix: this.film.print.hallLogo === 'format-cinity-led' ? '' : this.film.print.variant ?? '' })
      } else {
        if (this.film.print.filmLogo) {
          PrintBadge({ caption: this.film.record.format, logoName: this.film.print.filmLogo,
            tint: this.film.print.filmColor, onBlack: this.onBlack,
            suffix: this.film.print.filmLogo === 'format-cinity-led' ? '' : this.film.print.extra ?? '' })
        }
        if (this.film.print.dimension) { PrintBadge({ caption: this.film.print.dimension, onBlack: this.onBlack }) }
        if (!this.film.print.filmLogo && this.film.print.extra) {
          PrintBadge({ caption: this.film.print.extra, onBlack: this.onBlack })
        }
        ForEach(this.film.print.soundLogos, (logo: string) => {
          PrintBadge({ caption: this.film.record.format, logoName: logo, tint: this.film.print.filmColor, onBlack: this.onBlack })
        }, (logo: string): string => logo)
        if (!this.film.record.format) { Text('—').fontSize(15).fontColor(ink) }
      }
    }.width('100%')
  }
}

@ComponentV2
export struct TicketStub {
  @Require @Param film: Film
  @Local span: number = 0
  @Local tall: number = 0

  @Computed
  get fieldWidth(): string {
    const ui = this.getUIContext()
    return this.span > 0 && this.span - 44 < 228 * ui.fp2px(1) / ui.vp2px(1) ? '100%' : '47%'
  }

  @Builder
  cinema() {
    Column({ space: 4 }) {
      TicketField({ caption: '影院', contentText: this.film.record.cinema })
      if (this.film.record.region) {
        Text(this.film.record.region).fontSize(12).fontColor(muted)
      }
    }.alignItems(HorizontalAlign.Start)
  }

  @Builder
  hall() {
    Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween, space: { cross: LengthMetrics.vp(18) } }) {
      Column({ space: 5 }) {
        SmallLabel({ caption: '影厅' })
        if (this.film.record.hall || !this.film.record.special) {
          Text(this.film.record.hall || '—').fontSize($r('app.float.ticketField')).fontColor(ink)
        }
        if (this.film.record.special) {
          TicketTags({ film: this.film, hall: true })
        }
      }.alignItems(HorizontalAlign.Start).width(this.fieldWidth)
      TicketField({ caption: '座位', contentText: this.film.record.seat }).width(this.fieldWidth)
    }.width('100%')
  }

  @Builder
  formatLine() {
    Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween, space: { cross: LengthMetrics.vp(18) } }) {
      Column({ space: 5 }) {
        SmallLabel({ caption: '制式' })
        TicketTags({ film: this.film })
      }.alignItems(HorizontalAlign.Start).width(this.fieldWidth)
      TicketField({ caption: '票价', contentText: this.film.priceLabel, numeric: true, spoken: this.film.spokenPrice }).width(this.fieldWidth)
    }.width('100%')
  }

  @Builder
  stub() {
    Row({ space: 8 }) {
      Column({ space: 6 }) {
        Barcode({ digits: this.film.ticketNumber }).height(34).width('100%').constraintSize({ maxWidth: 140 })
        Text(this.film.ticketNumber).letterSpacing(this.span < 300 ? 1 : 2).maxLines(1)
          .maxFontSize(10).minFontSize(8).fontColor(muted).fontFamily(mono).id('ticketNumber')
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Column({ space: 4 }) {
        Row({ space: 5 }) {
          Text('第').fontSize(12).fontColor(muted)
          Text(this.film.ordinal.toString()).fontFamily(serif).maxLines(1).maxFontSize(40).minFontSize(14)
            .constraintSize({ maxWidth: Math.max(50, (this.span - 44) * 0.58 - 46) }).fontColor(ink)
          Text('部').fontSize(12).fontColor(muted)
        }.alignItems(VerticalAlign.Center)
        Text(this.film.viewingYear + ' 年第 ' + this.film.yearOrdinal + ' 部')
          .maxLines(1).maxFontSize(11).minFontSize(8).fontColor(muted)
      }.alignItems(HorizontalAlign.End).constraintSize({ maxWidth: '58%' })
    }.width('100%').height(99).padding({ left: 22, right: 22 })
  }

  build() {
    Column() {
      Column({ space: 18 }) {
        Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween, alignItems: ItemAlign.Center,
          space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(5) } }) {
          SmallLabel({ caption: '影见 · ADMIT ONE', tint: accent })
          if (this.film.relativeDate) {
            Text('待看 · ' + this.film.relativeDate).fontWeight(FontWeight.Medium).fontSize(11).fontColor(accent)
          } else {
            Text('No.' + this.film.ticketNumber).fontFamily(mono).fontSize(11).fontColor(muted)
          }
        }.width('100%')
        TicketField({ caption: '日期', contentText: this.film.fullDate, numeric: true, spoken: this.film.spokenDate })
        this.cinema()
        this.hall()
        this.formatLine()
        if (this.film.record.note) { TicketField({ caption: '备注', contentText: this.film.record.note }) }
        ForEach(this.film.record.customFields ?? [], (field: RecordCustomField) => {
          TicketField({ caption: field.name, contentText: field.value })
        }, (field: RecordCustomField, i: number): string => i + JSON.stringify(field))
      }.width('100%').padding({ left: 22, right: 22, top: 20, bottom: 24 }).alignItems(HorizontalAlign.Start)
      Perforation().height(1).width('100%')
      this.stub()
    }.width('100%').backgroundColor(surface).borderRadius($r('app.float.ticket'))
    .clipShape(this.tall > 100 ? paperCut(this.getUIContext(), this.span, this.tall, 'vertical') : undefined)
    .shadow({ radius: 10, color: '#30000000', offsetY: 4 })
    .onAreaChange((oldArea: Area, area: Area): void => {
      this.span = Number(area.width)
      this.tall = Number(area.height)
    })
  }
}
