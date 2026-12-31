import { Journal } from '../model/Journal'
import { Film } from '../model/Library'
import { logos } from '../model/Logos'
import { CinemaRank, FilmStatistics, FormatPart, Rewatch, rgb } from '../model/Statistics'
import { accent, amber, Chevron, iconColor, ink, line, mono, muted, surface } from './Design'
import { Poster } from './Poster'

const chainColors: Record<string, string> = {
  '万达': '#005BAC', '万象': '#292524', 'CGV': '#D91E2A', '卢米埃': '#5B2C82', '博纳': '#C8102E',
  '奥斯卡': '#B45309', '幸福蓝海': '#0369A1', '沃美': '#0F766E', '寰映': '#C8102E', '上影': '#C8102E',
  '横店': '#B91C1C', '中影': '#C8102E', '英皇': '#A16207', 'UME': '#1D4ED8', '金逸': '#DC2626',
  '大地': '#B91C1C', '耀莱成龙': '#92400E', '星轶': '#BE123C', '华夏': '#B91C1C', '保利': '#991B1B',
  '百老汇': '#EA580C', '嘉禾': '#EA580C', 'MCL': '#CA8A04', '星美': '#1D4ED8', '太平洋': '#0284C7',
  '苏宁': '#1E40AF', '文投': '#991B1B', '喜满客': '#DC2626', '海岸': '#0E7490', '宝能': '#B45309',
  '银兴': '#0369A1', '新天地': '#B91C1C', '嘉华': '#BE123C', '百丽宫': '#7F1D1D', '飞扬': '#2563EB',
  'Cinema City': '#BE123C', 'AMC': '#DC2626', 'Cinemark': '#B91C1C',
}

const formatMarks: Record<string, string> = {
  '杜比视界': 'dolby-vision', 'CINITY': 'cinity', '中国巨幕': 'cgs', '4DX': '4dx',
  'MX4D': 'mx4d', 'ScreenX': 'screenx', 'LUXE 巨幕': 'luxe', 'Onyx LED': 'onyx'
}

function mark(category: string): string {
  return 'format-' + (category.startsWith('IMAX') ? 'imax' : formatMarks[category] ?? '')
}

@Styles
function group() {
  .width('100%').backgroundColor(surface).borderRadius(18).padding({ left: 14, right: 14, top: 6, bottom: 6 })
}

@ComponentV2
export struct StatsTaste {
  @Require @Param stats: FilmStatistics
  @Require @Param journal: Journal
  @Require @Param wide: boolean
  @Require @Param fontScale: number
  @Local selected: string = ''
  @Local allFormats: boolean = false
  @Local allRanks: boolean = false

  @Computed
  get special(): number {
    const n = this.stats.specialFormatCount ?? this.stats.formats.reduce((sum: number, part: FormatPart): number =>
      sum + (['普通 2D', '普通 3D', '其他'].includes(part.category) ? 0 : part.count), 0)
    return Math.round(n * 100 / Math.max(1, this.stats.totalScreenings))
  }

  private inspect(category: string): void {
    const ids = this.journal.library.items.filter((film: Film): boolean =>
      (!this.stats.selectedYear || film.viewingYear === this.stats.selectedYear) && film.print.category === category)
      .map((film: Film): string => film.record.id)
    this.journal.visits(category, ids)
  }

  @Builder
  formats() {
    Column({ space: 10 }) {
      Row() {
        Text('银幕与制式').fontSize(17).fontWeight(600).fontColor(ink).layoutWeight(1)
        Text('特效厅占 ' + this.special + '%').fontSize(12).fontColor(accent).id('formatValue')
      }.width('100%')
      Column() {
        Row({ space: 2 }) {
          Repeat<FormatPart>(this.stats.formats).each((p: RepeatItem<FormatPart>) => {
            Stack() {
              Row().height(16).width('100%').backgroundColor(rgb(p.item.colorHex)).borderRadius(4)
                .opacity(!this.selected || this.selected === p.item.category ? 1 : .24)
            }.height(40).layoutWeight(Math.max(3, p.item.share * 100)).id('segment-' + p.index)
            .accessibilityText(p.item.category + ' ' + Math.round(p.item.share * 100) + '%')
            .accessibilitySelected(this.selected === p.item.category)
            .onClick((): void => {
              this.selected = this.selected === p.item.category ? '' : p.item.category
              if (this.selected && p.index! >= 6) { this.allFormats = true }
            })
          }).key((part: FormatPart): string => part.category)
        }.width('100%')
        Repeat<FormatPart>(this.stats.formats.slice(0, this.allFormats ? this.stats.formats.length : 6))
          .each((p: RepeatItem<FormatPart>) => {
            if (p.index) { Divider().color(line) }
            Row({ space: 8 }) {
              Text('●').fontSize('9vp').fontColor(rgb(p.item.colorHex)).accessibilityLevel('no')
              if (logos.has(mark(p.item.category))) {
                Image(logos.get(mark(p.item.category))!.source).height(12)
                  .width(Math.min(74, 12 * logos.get(mark(p.item.category))!.ratio)).objectFit(ImageFit.Contain)
                  .colorFilter(iconColor(this.getUIContext(), ink))
              }
              Text(p.item.category.startsWith('IMAX') ? p.item.category.slice(5) :
                logos.has(mark(p.item.category)) ? '' : p.item.category).fontSize(13).fontColor(ink).layoutWeight(1)
              Text(p.item.count + ' 场').fontSize(12).fontColor(ink)
              Text(Math.round(p.item.share * 100) + '%').fontSize(11).fontFamily(mono).fontColor(muted)
              Chevron({ side: 10 })
            }.width('100%').constraintSize({ minHeight: 46 }).padding(5).borderRadius(9)
            .backgroundColor(this.selected === p.item.category ? '#25F59E0B' : Color.Transparent)
            .accessibilityGroup(true).accessibilityText(p.item.category + ' ' + p.item.count + ' 场')
            .id('format-' + p.index).onClick((): void => this.inspect(p.item.category))
          }).key((part: FormatPart): string => part.category)
        if (this.stats.formats.length > 6) {
          Text(this.allFormats ? '收起' : '展开全部 ' + this.stats.formats.length + ' 种制式')
            .fontSize(13).fontColor(accent).padding(12).onClick((): void => { this.allFormats = !this.allFormats })
        }
      }.group().id('formats')
    }.width('100%')
  }

  @Builder
  badge(rank: CinemaRank, side: number) {
    if (rank.logo && logos.has(rank.logo)) {
      Image(logos.get(rank.logo)!.source).width(side).height(side).objectFit(ImageFit.Contain).borderRadius(side / 4).clip(true)
    } else {
      Text((rank.chain || rank.name).slice(0, 2)).fontColor(Color.White).fontSize(side / 3).textAlign(TextAlign.Center)
        .width(side).height(side).borderRadius(side / 4).backgroundColor('#827E4A')
    }
  }

  private visit(rank: CinemaRank): void { this.journal.cinema(rank.region + '\n' + rank.name.trim()) }

  @Builder
  leader(rank: CinemaRank) {
    Row({ space: 12 }) {
      this.badge(rank, 48)
      Column({ space: 5 }) {
        Text('NO.1   最常去').fontSize(11).fontWeight(700).fontColor(amber)
        Text(rank.name).fontSize(16).fontWeight(600).fontColor(Color.White)
        Text((rank.region ? rank.region + ' · ' : '') + rank.count + ' 场 · 占 ' +
          Math.round(100 * rank.count / this.stats.totalScreenings) + '%').fontSize(12).fontColor('#E0FFFFFF')
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      Chevron({ tint: '#CCFFFFFF' })
    }.width('100%').padding(16).borderRadius(18).linearGradient({ direction: GradientDirection.Right,
      colors: [[chainColors[rank.chain] ?? '#234567', 0], ['#1A1816', 1]] })
    .shadow({ radius: 12, color: '#22000000', offsetY: 5 }).id('rank-0').onClick((): void => this.visit(rank))
  }

  @Builder
  venues() {
    Column({ space: 10 }) {
      Row() {
        Text('常去影院').fontSize(17).fontColor(ink).fontWeight(600).layoutWeight(1)
        Text('全部 ' + this.stats.uniqueCinemas + ' 家 ›').fontSize(13).fontColor(accent).id('allVenues')
          .onClick((): void => this.journal.panel('cinemas'))
      }.width('100%')
      if (!this.stats.topCinemas.length) {
        Text('暂未记录影院').fontColor(muted).fontSize(13)
      } else {
        this.leader(this.stats.topCinemas[0])
      }
      if (this.stats.topCinemas.length > 1) {
        Column() {
          Repeat<CinemaRank>(this.stats.topCinemas.slice(1, this.allRanks ? 10 : 5)).each((r: RepeatItem<CinemaRank>) => {
            if (r.index) { Divider().color(line) }
            Row({ space: 9 }) {
              Text(String(r.index! + 2).padStart(2, '0')).fontSize(11).fontFamily(mono).fontColor(muted)
              this.badge(r.item, 32)
              Column({ space: 3 }) {
                Text(r.item.name).fontSize(13).fontWeight(500).fontColor(ink)
                if (r.item.region) { Text(r.item.region).fontSize(11).fontColor(muted) }
              }.layoutWeight(1).alignItems(HorizontalAlign.Start)
              Text(r.item.count + ' 场').fontFamily(mono).fontSize(12).fontColor(ink)
              Chevron({ side: 10 })
            }.width('100%').padding({ top: 10, bottom: 10 }).id('rank-' + (r.index! + 1))
            .onClick((): void => this.visit(r.item))
          }).key((r: CinemaRank): string => r.region + '\n' + r.name)
          if (this.stats.topCinemas.length > 5) {
            Text(this.allRanks ? '收起' : '展开 TOP ' + this.stats.topCinemas.length)
              .fontSize(13).fontColor(accent).padding(12).onClick((): void => { this.allRanks = !this.allRanks })
          }
        }.group()
      }
    }.width('100%')
  }

  build() {
    Scroll() {
      Column({ space: 22 }) {
        if (this.wide) {
          Row({ space: 16 }) {
            Column() { this.formats() }.layoutWeight(1)
            Column() { this.venues() }.layoutWeight(1)
          }.width('100%').alignItems(VerticalAlign.Top)
        } else {
          this.formats()
          this.venues()
        }
        Text((this.stats.selectedYear ? this.stats.selectedYear + ' 年' : '历年') + '重看收藏')
          .fontSize(17).fontWeight(600).fontColor(ink)
        if (!this.stats.rewatched.length) {
          Text('暂无二刷影片').fontSize(13).fontColor(muted)
        } else {
          List({ space: 14 }) {
            Repeat<Rewatch>(this.stats.rewatched).each((r: RepeatItem<Rewatch>) => {
              ListItem() {
                Column({ space: 5 }) {
                  Stack({ alignContent: Alignment.TopEnd }) {
                    if (this.journal.byId.has(r.item.recordIDs[0])) {
                      Poster({ film: this.journal.byId.get(r.item.recordIDs[0])!, posterWidth: 104, corner: 10, pixels: 342 })
                    }
                    Text('×' + r.item.count).fontColor('#211806').fontSize(12).fontFamily(mono).fontWeight(700)
                      .padding({ left: 6, right: 6, top: 3, bottom: 3 }).backgroundColor(amber).borderRadius(12).margin(6)
                  }
                  Text(r.item.title).fontColor(ink).fontSize(13).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text('最近 ' + r.item.latestDate).fontColor(muted).fontSize(10).maxLines(2)
                }.alignItems(HorizontalAlign.Start).width(104)
              }.id('rewatch-' + r.index).onClick((): void => this.journal.visits(r.item.title, r.item.recordIDs))
            }).key((r: Rewatch): string => r.title)
          }.width('100%').height(170 + 50 * this.fontScale).listDirection(Axis.Horizontal).alignListItem(ListItemAlign.Start)
          .scrollBar(BarState.Off).id('rewatches')
        }
      }.width('100%').alignItems(HorizontalAlign.Start).padding({ left: 16, right: 16, top: 16, bottom: this.journal.insets.bottom + 44 })
    }.width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off).id('statsTaste')
  }
}
