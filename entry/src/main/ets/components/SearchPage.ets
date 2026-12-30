import { common } from '@kit.AbilityKit'
import { Journal } from '../model/Journal'
import { Cinema, Film, YearBlock } from '../model/Library'
import { logos } from '../model/Logos'
import { GridAnchor, TileLayout } from '../model/HomeFeed'
import { CinemaHit, SearchFilter, SearchResults } from '../model/Discovery'
import { floatingTitle, accent, Chevron, iconColor, ink, line, muted, paper, SmallLabel, surface, themeColor, PageFocus } from './Design'
import { QueryField, ToolHeader } from './DiscoveryParts'
import { LibraryTile, UndoBar } from './Home'
import { minimalRevealScroll } from './TicketMotion'

interface ChoiceOptions {
  label: string
  all: string
  chosen: string
  values: string[]
}

const sortNames: string[] = ['最新观影', '最早观影', '票价从高到低', '票价从低到高', '片名 A–Z']
const sortIds: string[] = ['dateDesc', 'dateAsc', 'priceDesc', 'priceAsc', 'titleAsc']

@ComponentV2
struct SearchPill {
  @Require @Param caption: string
  @Param chosen: boolean = false
  @Param hasOptions: boolean = false
  @Param sorting: boolean = false

  build() {
    Row({ space: 4 }) {
      if (this.sorting || this.caption === '有原图') {
        Image(this.sorting ? $r('app.media.action_sort') : $r('app.media.ticket')).width(13).height(13)
          .objectFit(ImageFit.Contain).colorFilter(iconColor(this.getUIContext(), this.chosen ? accent : ink))
      }
      Text(this.caption).fontSize(12.5).lineHeight(16).fontWeight(this.chosen ? FontWeight.Bold : FontWeight.Medium)
        .maxLines(1).fontColor(this.chosen ? accent : ink)
      if (this.hasOptions) {
        Chevron({ tint: this.chosen ? accent : ink, side: 10 }).rotate({ angle: 90 }).opacity(0.73)
      }
    }.padding({ left: 11, right: 11, top: 6, bottom: 6 })
    .backgroundColor(this.chosen ? 0x24000000 + (themeColor(this.getUIContext(), accent) & 0xFFFFFF) : surface)
    .border({ color: this.chosen ? 0x73000000 + (themeColor(this.getUIContext(), accent) & 0xFFFFFF) : line, width: 1 })
    .borderRadius(24).accessibilitySelected(this.chosen)
  }
}

@ComponentV2
export struct SearchPage {
  @Require @Param journal: Journal
  @Local span: number = 0
  @Local scaleFactor: number = 1
  @Local term: string = ''
  @Local typing: boolean = false
  @Local yearText: string = ''
  @Local city: string = ''
  @Local formatText: string = ''
  @Local cinemaKey: string = ''
  @Local photos: string[] = []
  @Local onlyPhoto: boolean = false
  @Local sortIndex: number = 0
  @Local found?: SearchResults
  @Local pending: boolean = false
  private scroller: Scroller = new Scroller()
  private anchor: GridAnchor = new GridAnchor(this.scroller)
  private firstDisplay: boolean = true
  private timer: number = -1
  private request: number = 0

  get filtered(): boolean {
    return !!(this.yearText || this.city || this.formatText || this.cinemaKey || this.onlyPhoto || this.sortIndex)
  }

  get active(): boolean { return this.filtered || !!this.term.trim() }

  @Computed
  get grid(): TileLayout {
    const width = this.span - this.journal.insets.left - this.journal.insets.right
    return new TileLayout(Math.max(100, width), this.journal.tickets, this.scaleFactor, this.journal.posterColumns)
  }

  @Computed
  get items(): Film[] {
    const result: Film[] = []
    if (this.journal.library.items.length > 0) {
      this.found?.ids.forEach((id: string): void => {
        const film = this.journal.byId.get(id)
        if (film) { result.push(film) }
      })
    }
    return result
  }

  @Computed
  get rows(): Film[][] {
    const rows: Film[][] = []
    const n = this.grid.columns
    for (let i = 0; i < this.items.length; i += n) { rows.push(this.items.slice(i, i + n)) }
    return rows
  }

  aboutToAppear(): void {
    this.journal.registerReveal('search', this.revealSource)
    this.journal.photos().then((ids: string[]): void => { this.photos = ids })
  }

  aboutToDisappear(): void {
    this.anchor.save('')
    this.journal.unregisterReveal('search', this.revealSource)
    this.request++
    clearTimeout(this.timer)
  }

  @Monitor('span', 'scaleFactor', 'journal.tickets', 'journal.posterColumns')
  reposition(): void {
    this.journal.keepDetailVisible(this.anchor, 'found-')
    if (!this.anchor.id) { return }
    const index = this.items.findIndex((f: Film): boolean => f.record.id === this.anchor.id)
    if (index >= 0) { this.anchor.restore(this.getUIContext(), 1 + Math.floor(index / this.grid.columns), this.grid) }
  }

  private revealSource = (id: string): boolean => {
    const rowIdx = this.rows.findIndex((row: Film[]): boolean => row.some((f: Film): boolean => f.record.id === id))
    if (rowIdx < 0) { return false }
    return minimalRevealScroll(this.getUIContext(), this.scroller, 'found-' + id, 'results', 0, 'resultCount')
  }

  private hideKeyboard(): void { this.getUIContext().getFocusController().clearFocus() }

  @Monitor('journal.photoRevision')
  updatePhotos(): void {
    this.journal.photos().then((ids: string[]): void => {
      this.photos = ids
      if (this.onlyPhoto) { this.refresh(false) }
    })
  }

  @Monitor('journal.library')
  updateData(): void {
    if (this.cinemaKey && !this.journal.byCinema.has(this.cinemaKey)) { this.cinemaKey = '' }
    this.refresh(false)
  }

  private refresh(reset: boolean = true, typing: boolean = false): void {
    const serial = ++this.request
    if (reset) { this.anchor.save('') }
    clearTimeout(this.timer)
    if (!this.active) { this.found = undefined; this.pending = false; return }
    this.pending = true
    this.timer = setTimeout((): void => { this.lookup(serial, reset) }, typing ? 80 : 0)
  }

  private async lookup(serial: number, reset: boolean): Promise<void> {
    const branch = this.journal.byCinema.get(this.cinemaKey)
    const filter: SearchFilter = {
      query: this.term, sort: sortIds[this.sortIndex], year: this.yearText ? parseInt(this.yearText) : undefined,
      region: branch?.region ?? (this.city || undefined), formatCategory: this.formatText || undefined, cinema: branch?.name,
      onlyWithPhoto: this.onlyPhoto, photoIDs: this.onlyPhoto ? this.photos : undefined
    }
    try {
      const result = await this.journal.results(filter)
      if (serial !== this.request) { return }
      if (reset && (this.items.length || this.found?.cinemas.length)) {
        this.scroller.scrollToIndex(0, false, ScrollAlign.START)
      }
      this.found = result
    } catch (e) {
      if (serial === this.request) { this.journal.problem = (e as Error).message }
    } finally {
      if (serial === this.request) { this.pending = false }
    }
  }

  private clearFilters(): void {
    this.yearText = ''
    this.city = ''
    this.formatText = ''
    this.cinemaKey = ''
    this.onlyPhoto = false
    this.sortIndex = 0
    this.refresh()
  }

  private resetAll(): void {
    this.hideKeyboard()
    this.term = ''
    this.clearFilters()
  }

  private select(label: string, choice: string): void {
    if (label === '年份') { this.yearText = choice }
    if (label === '地区') {
      this.city = choice
      if (this.journal.byCinema.get(this.cinemaKey)?.region !== choice) { this.cinemaKey = '' }
    }
    if (label === '制式') { this.formatText = choice }
    if (label === '影院') { this.cinemaKey = choice }
    if (label === '排序') { this.sortIndex = Math.max(0, sortNames.indexOf(choice)) }
    this.refresh()
  }

  private display(label: string, entry: string): string {
    return label === '影院' ? (this.journal.byCinema.get(entry)?.label ?? '') : entry
  }

  private caption(label: string, entry: string): string {
    const text = this.display(label, entry)
    return label === '影院' && text.length > 8 ? text.slice(0, 7) + '…' : text || label
  }

  private options(label: string, all: string, chosen: string, values: string[]): MenuElement[] {
    const options: MenuElement[] = []
    if (all) { options.push({ value: all + (!chosen ? '  ✓' : ''), action: (): void => this.select(label, '') }) }
    for (const entry of values) {
      const current = entry === chosen || (label === '排序' && !chosen && entry === sortNames[0])
      options.push({ value: this.display(label, entry) + (current ? '  ✓' : ''), action: (): void => this.select(label, entry) })
    }
    return options
  }

  @Builder
  choice($$: ChoiceOptions) {
    Row() {
      SearchPill({ caption: this.caption($$.label, $$.chosen),
        chosen: !!$$.chosen, hasOptions: true, sorting: $$.label === '排序' })
    }.height(45).bindMenu(this.options($$.label, $$.all, $$.chosen, $$.values)).id('filter-' + $$.label)
  }

  @Builder
  filters() {
    Scroll() {
      Row({ space: 7 }) {
        this.choice({ label: '年份', all: '全部年份', chosen: this.yearText, values: this.journal.library.sections.map((s: YearBlock): string => s.year + ' 年') })
        if (this.journal.library.regions.length) {
          this.choice({ label: '地区', all: '全部城市', chosen: this.city, values: this.journal.library.regions })
        }
        if (this.journal.library.formats.length) {
          this.choice({ label: '制式', all: '全部制式', chosen: this.formatText, values: this.journal.library.formats })
        }
        if (this.journal.library.cinemas.length) {
          this.choice({ label: '影院', all: '全部影院', chosen: this.cinemaKey, values: this.journal.library.cinemas
            .filter((c: Cinema): boolean => !this.city || c.region === this.city).map((c: Cinema): string => c.key) })
        }
        if (this.photos.length || this.onlyPhoto) {
          SearchPill({ caption: '有原图', chosen: this.onlyPhoto }).id('photos')
            .onClick((): void => { this.onlyPhoto = !this.onlyPhoto; this.refresh() })
        }
        this.choice({ label: '排序', all: '', chosen: this.sortIndex ? sortNames[this.sortIndex] : '', values: sortNames })
        if (this.filtered) {
          Image($r('sys.media.ohos_ic_public_close')).width(44).height(44).padding(13)
            .fillColor(muted).accessibilityText('重置筛选').id('resetFilters')
            .onClick((): void => this.clearFilters())
        }
      }.padding({ left: 16, right: 16 })
    }.height(56).width('100%').scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
    .align(Alignment.Start).id('filters')
    Divider().color(line)
  }

  @Builder
  suggestions(label: string, choices: string[]) {
    if (choices.length > 0) {
      Column({ space: 10 }) {
        SmallLabel({ caption: label === '地区' ? '城市' : '制式与特效厅' })
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(choices.slice(0, 8), (entry: string) => {
            SearchPill({ caption: entry }).margin({ right: 8, bottom: 9 }).id('suggest-' + entry)
              .onClick((): void => this.select(label, entry))
          }, (entry: string): string => entry)
        }.width('100%')
      }.alignItems(HorizontalAlign.Start)
    }
  }

  private logo(hit: CinemaHit): ResourceStr {
    const name = this.journal.byId.get(hit.id)?.print.chainLogo ?? ''
    return logos.get(name)?.source ?? $r('app.media.film')
  }

  @Builder
  cinemaRows() {
    Column({ space: 10 }) {
      SmallLabel({ caption: '影院' })
      Column() {
        Repeat<CinemaHit>(this.found?.cinemas ?? []).each((hit: RepeatItem<CinemaHit>) => {
          if (hit.index > 0) { Divider().color(line).margin({ left: 64 }).width('calc(100% - 64vp)') }
          Row({ space: 12 }) {
            Image(this.logo(hit.item)).width(40).height(40).objectFit(ImageFit.Contain).borderRadius(8)
            Column({ space: 4 }) {
              Text(hit.item.name).fontSize(15).fontWeight(FontWeight.Medium).fontColor(ink)
              Text((hit.item.region || '城市未填') + ' · 去过 ' + hit.item.visits + ' 次').fontSize(12).fontColor(muted)
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            Chevron().opacity(0.65)
          }.padding({ left: 14, right: 14, top: 11, bottom: 11 }).width('100%').id('cinema-' + hit.item.name)
          .onClick((): void => { this.hideKeyboard(); this.journal.cinema(hit.item.region + '\n' + hit.item.name) })
        }).key((hit: CinemaHit): string => hit.region + '\n' + hit.name)
      }.width('100%').borderRadius(16).backgroundColor(surface).border({ color: line, width: 1 })
    }.alignItems(HorizontalAlign.Start).width('100%').margin({ bottom: 8 })
  }

  @Builder
  resultList() {
    List({ scroller: this.scroller }) {
      ListItem() {
        Column({ space: 10 }) {
          if (this.found?.cinemas.length) { this.cinemaRows() }
          Text(this.items.length + ' 场').fontColor(muted).fontSize(12).letterSpacing(1).margin({ left: 4 }).id('resultCount')
        }.padding({ left: 16, right: 16, top: 14, bottom: 13 }).width('100%').alignItems(HorizontalAlign.Start)
      }
      Repeat<Film[]>(this.rows).each((row: RepeatItem<Film[]>) => {
        ListItem() {
          Row({ space: this.grid.gap }) {
            Repeat<Film>(row.item).each((cell: RepeatItem<Film>) => {
              LibraryTile({ journal: this.journal, recordId: cell.item.record.id, grid: this.grid, scene: 'found-' })
                .id('result-' + cell.item.record.id).onClick((): void => {
                  this.hideKeyboard()
                  this.journal.open(cell.item, this.items, 'found-', 'search')
                })
            }).key((film: Film): string => film.record.id)
          }.padding({ left: this.grid.margin, right: this.grid.margin, bottom: this.journal.tickets ? 18 : 22 })
          .width('100%').alignItems(VerticalAlign.Top)
        }
      }).key((films: Film[]): string => films[0].record.id).virtualScroll()
    }.width('100%').layoutWeight(1).id('results').cachedCount(3).contentEndOffset(this.journal.insets.bottom + 68)
    .onScrollIndex((first: number): void => { this.anchor.first = first })
    .onDidScroll((_dy: number, state: ScrollState): void => this.anchor.track(state))
    .onScrollStop((): void => this.anchor.settle(this.rows[this.anchor.first - 1]?.[0]?.record.id ?? ''))
    .scrollBar(BarState.Off).onScrollStart((): void => this.hideKeyboard())
  }

  @Builder
  header() {
    ToolHeader({ inTitleBar: true, journal: this.journal, caption: '搜索与筛选', layoutAction: true })
  }

  build() {
    NavDestination() {
      Stack() {
        Column() {
          QueryField({ keyName: 'query', prompt: '片名、影院、城市、制式、备注、自定义栏', currentText: this.term,
            collapsible: true, focusChanged: (value: boolean): void => { this.typing = value },
            update: (text: string): void => { this.term = text; this.refresh(true, true) } })
          this.filters()
          if (!this.active) {
            Scroll() {
              Column({ space: 14 }) {
                this.suggestions('地区', this.journal.library.regions)
                this.suggestions('制式', this.journal.library.formats)
                Text('用空格分隔多个关键词，可叠加年份、地区、制式、影院筛选与排序。').fontSize(13).fontColor(muted).lineHeight(20)
              }.width('100%').padding(20).alignItems(HorizontalAlign.Start)
            }.align(Alignment.Top).layoutWeight(1).width('100%').onScrollStart((): void => this.hideKeyboard())
          } else if (this.items.length || this.found?.cinemas.length) {
            this.resultList()
          } else if (this.pending) {
            LoadingProgress().color(accent).width(34).height(34).margin({ top: 60 })
          } else {
            Column({ space: 10 }) {
              Image($r('app.media.search')).width(42).height(42).colorFilter(iconColor(this.getUIContext(), muted))
              Text('没有符合条件的记录').fontSize(18).fontColor(ink)
                .fontWeight(FontWeight.Bold)
              Button('重置搜索与筛选').fontColor(accent).backgroundColor(Color.Transparent)
                .id('resetAll').onClick((): void => {
                  this.resetAll()
                })
            }.layoutWeight(1).width('100%').justifyContent(FlexAlign.Center)
          }
        }.width('100%').height('100%')
        if (this.journal.undoable) { UndoBar({ journal: this.journal, span: this.span }) }
      }.width('100%').height('100%').padding(this.journal.insets.belowTitle).backgroundColor(paper).onAreaChange((oldArea: Area, area: Area): void => {
        this.span = Number(area.width)
        this.scaleFactor = (this.getUIContext().getHostContext() as common.UIAbilityContext).config.fontSizeScale ?? 1
      })
    }.title({ builder: this.header, height: this.journal.insets.top + 60 }, floatingTitle).hideBackButton(true).onShown((): void => {
      if (this.firstDisplay) {
        this.firstDisplay = false
        this.getUIContext().getFocusController().requestFocus('query')
      }
    }).onBackPressed((): boolean => false)
    .systemTransition(this.journal.pageTransition)
    .attributeModifier(new PageFocus(this.journal.openForms > 0))
  }
}
