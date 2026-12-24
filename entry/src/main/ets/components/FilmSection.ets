import { common } from '@kit.AbilityKit'
import { i18n } from '@kit.LocalizationKit'
import { Journal } from '../model/Journal'
import { Film } from '../model/Library'
import { DetailsState, FilmCard, FilmRating } from '../model/FilmCatalog'
import { accent, iconColor, ink, line, muted, serif, SmallLabel, surface, themeColor } from './Design'

function countryName(code: string): string {
  if (code === 'HK') { return '中国香港' }
  if (code === 'MO') { return '中国澳门' }
  if (code === 'TW') { return '中国台湾' }
  try {
    return i18n.System.getDisplayCountry(code, 'zh-Hans-CN') || code
  } catch {
    return code
  }
}

@ComponentV2
struct FilmFacts {
  @Require @Param card: FilmCard
  @Local expanded: boolean = false
  @Local capacity: number = 4

  @Computed
  get columns(): number {
    const n = this.card.ratings.length
    return n === 4 && this.capacity === 3 ? 2 : Math.min(Math.max(1, n), this.capacity)
  }

  private tint(source: string): string {
    const dark = (themeColor(this.getUIContext(), ink) & 255) > 128
    if (source === 'TMDB') { return dark ? '#22D3EE' : '#0E7490' }
    if (source === 'IMDb') { return dark ? '#F5C518' : '#A16207' }
    if (source === '烂番茄') { return dark ? '#F87171' : '#B91C1C' }
    return dark ? '#4ADE80' : '#15803D'
  }

  private facts(): string {
    return [this.card.facts, this.card.countries.map((c: string): string => countryName(c)).join('、')]
      .filter((s: string): boolean => s.length > 0).join(' · ')
  }

  @Builder
  credit(label: string, value: string) {
    Row({ space: 10 }) {
      Text(label).fontSize(12).lineHeight(20).fontColor(muted).constraintSize({ minWidth: 30 })
      Text(value).fontSize(13).lineHeight(20).fontColor(ink).opacity(0.9).layoutWeight(1)
    }.width('100%').alignItems(VerticalAlign.Top)
  }

  build() {
    Column({ space: 12 }) {
      if (this.card.ratings.length > 0) {
        Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Center }) {
          Repeat<FilmRating>(this.card.ratings).each((tile: RepeatItem<FilmRating>) => {
            Column({ space: 5 }) {
              Text(tile.item.source).fontWeight(FontWeight.Bold).fontSize(11).fontColor(this.tint(tile.item.source))
              Text(tile.item.value).fontFamily(serif).fontSize(25).fontColor(ink)
              if (tile.item.detail) {
                Text(tile.item.detail).fontSize(10).fontColor(muted).textAlign(TextAlign.Center)
              }
            }.width((100 / this.columns) + '%').margin({ top: tile.index >= this.columns ? 12 : 0 })
            .border({ width: { left: tile.index % this.columns ? 1 : 0 }, color: line })
          }).key((score: FilmRating): string => score.source)
        }.width('100%').padding({ bottom: 6 }).onAreaChange((oldArea: Area, area: Area): void => {
          const scale = (this.getUIContext().getHostContext() as common.UIAbilityContext).config.fontSizeScale ?? 1
          this.capacity = Math.max(1, Math.floor(Number(area.width) / (70 * scale)))
        })
      }
      if (this.facts()) {
        Text(this.facts()).fontWeight(FontWeight.Medium).fontSize(14).lineHeight(22).fontColor(ink)
      }
      if (this.card.directors || this.card.cast || this.card.originalTitle) {
        Column({ space: 8 }) {
          if (this.card.directors) { this.credit('导演', this.card.directors) }
          if (this.card.cast) { this.credit('主演', this.card.cast) }
          if (this.card.originalTitle) { this.credit('原名', this.card.originalTitle) }
        }.width('100%')
      }
      if (this.card.overview) {
        if (this.card.tagline) {
          Text(this.card.tagline).fontSize(14).fontColor(ink).fontFamily(serif)
            .fontStyle(FontStyle.Italic).fontWeight(FontWeight.Medium).lineHeight(21)
        }
        Text(this.card.overview).fontSize(14).fontColor(ink).opacity(0.85).lineHeight(22)
          .maxLines(this.expanded || this.card.overview.length <= 60 ? undefined : 4).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.card.overview.length > 60) {
          Button(this.expanded ? '收起' : '展开全部').fontColor(accent).backgroundColor(Color.Transparent)
            .fontSize(14).height(36).onClick((): void => { this.expanded = !this.expanded })
        }
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}

@ComponentV2
export struct FilmSection {
  @Require @Param journal: Journal
  @Require @Param film: Film
  @Local details?: DetailsState
  private generation: number = 0
  private lastId: number = -1
  private lastTitle: string = ''

  aboutToAppear(): void { this.refresh() }
  aboutToDisappear(): void { this.generation++ }

  @Monitor('film', 'journal.keys')
  refresh(): void {
    const id = this.film.poster?.id ?? 0
    const title = this.film.record.title
    if (id !== this.lastId || title !== this.lastTitle) { this.details = undefined }
    this.lastId = id
    this.lastTitle = title
    const request = ++this.generation
    const keys = this.journal.keys
    this.journal.catalog.details(title, id, keys.tmdb, keys.omdb, (state: DetailsState): void => {
      if (this.generation === request) { this.details = state }
    })
  }

  private note(): string {
    if (this.details?.error) { return this.details.error }
    if (this.details?.loaded) { return '' }
    if (!this.film.poster && (this.film.posterUpdatedAt ?? 0) > 0) {
      return '已选择文字海报。点「手动匹配」可重新选择影片。'
    }
    if (!this.journal.keys.tmdb) { return '在设置中填写 TMDB Key，查看海报、评分和影片资料。' }
    if (!this.film.poster) {
      return this.film.posterUpdatedAt === null && this.journal.matcher.invalid ? 'TMDB Key 无效，请到设置中检查。' : '尚未匹配到影片，可以按原名或英文名手动搜索。'
    }
    return ''
  }

  private async open(url: string): Promise<void> {
    try {
      const host = this.getUIContext().getHostContext() as common.UIAbilityContext
      await host.openLink(url)
    } catch {
      this.journal.problem = '未找到可打开链接的应用。'
    }
  }

  @Builder
  link(label: string, background: string, tint: ResourceColor) {
    Button(label + ' ↗').backgroundColor(background).fontColor(tint).fontSize(13).fontWeight(FontWeight.Bold)
      .height(37).padding({ left: 13, right: 13 }).margin({ right: 9, bottom: 4 }).id('link-' + label)
      .onClick((): void => {
        const card = this.details?.card
        const url = label === '豆瓣' ? card?.douban : label === 'IMDb' ? card?.imdb : card?.tmdb
        if (url) { this.open(url) }
      })
  }

  build() {
    Column({ space: 13 }) {
      Row() {
        SmallLabel({ caption: '影片资料' })
        Blank()
        Row({ space: 5 }) {
          Image($r('app.media.search')).width(16).height(16).colorFilter(iconColor(this.getUIContext(), accent))
          Text(this.film.poster ? '换海报' : '手动匹配').fontSize(14).fontColor(accent).fontWeight(FontWeight.Medium)
        }.height(40).id('changePoster-' + this.film.record.id)
        .onClick((): void => this.journal.pickPoster(this.film.record.title))
      }.width('100%')
      if (this.details?.loaded) { FilmFacts({ card: this.details!.card }) }
      if (this.details?.refreshing) { LoadingProgress().width(22).height(22).color(accent) }
      if (this.note()) {
        Text(this.note()).fontSize(14).fontColor(muted).lineHeight(21)
        Row() {
          if (this.details?.error || (this.film.posterUpdatedAt === null && this.journal.keys.tmdb)) {
            Button(this.film.poster ? '重试' : '重新匹配').backgroundColor(Color.Transparent).fontColor(accent)
              .fontSize(14).id('retryFilm-' + this.film.record.id).onClick((): void => {
                if (this.film.poster) { this.refresh() } else { this.journal.matchMissing(true) }
              })
          }
          Button('海报与评分设置').backgroundColor(Color.Transparent).fontColor(accent).fontSize(14)
            .id('filmKeys-' + this.film.record.id).onClick((): void => this.journal.panel('keys'))
        }
      }
      if (this.details) {
        Flex({ wrap: FlexWrap.Wrap }) {
          this.link('豆瓣', '#2E963D', Color.White)
          if (this.details.card.imdb) { this.link('IMDb', '#F5C518', Color.Black) }
          if (this.details.card.tmdb) { this.link('TMDB', '#0D253F', '#01B4E4') }
        }.width('100%')
      }
    }.width('100%').alignItems(HorizontalAlign.Start).backgroundColor(surface)
    .borderRadius(20).border({ width: 1, color: line }).padding(17).id('filmInfo-' + this.film.record.id)
  }
}
