import { common } from '@kit.AbilityKit'
import { Journal } from '../model/Journal'
import { GridAnchor, TileLayout } from '../model/HomeFeed'
import { Film, spokenSummary } from '../model/Library'
import { logos } from '../model/Logos'
import { CinemaEdit, CinemaPreview, Footprint, Frequency, Proposal, SoundMark, Venue, VenueDesk, VenueFilter,
  VenueGroup, VenueTask } from '../model/Venues'
import { accent, amber, Chevron, EmptyState, floatingTitle, iconColor, ink, keyboardOpen, line, mono, muted, onAccent, paper, serif, SmallLabel, surface, themeColor, TitleMaterial, PageFocus } from './Design'
import { Poster, PosterTile, PrintBadge } from './Poster'
import { QueryField, ToolHeader } from './DiscoveryParts'
import { SettingField } from './PanelParts'
import { Footprints, LocationPage } from './Footprints'
import { mapTitleHeight } from './MapCanvas'
import { minimalRevealScroll } from './TicketMotion'
import { VenueMark } from './VenueMark'

@ComponentV2
export struct VenuePage {
  @Require @Param journal: Journal
  @Require @Param page: string
  @Local private desk?: VenueDesk
  @Local private byKey: Map<string, Venue> = new Map<string, Venue>()
  @Local private filter: VenueFilter = {}
  @Local private city: string = ''
  @Local private full: boolean = false
  @Local private fitMap: number = 0
  private request: number = 0
  private localBack?: () => boolean = undefined

  aboutToAppear(): void { this.refresh() }
  aboutToDisappear(): void { this.request++ }

  @Monitor('journal.library')
  async refresh(): Promise<void> {
    const seq = ++this.request
    try {
      const result = await this.journal.venues(this.filter)
      if (seq !== this.request) { return }
      const index = new Map<string, Venue>()
      result.venues.forEach((v: Venue): void => { index.set(v.key, v) })
      this.byKey = index
      this.desk = result
      if (this.city && !result.cities.some((c: Footprint): boolean => c.name === this.city)) { this.city = '' }
    } catch {
      if (seq === this.request) { this.journal.problem = '无法读取影院，请返回后重试。' }
    }
  }

  @Computed
  get pending(): Proposal[] {
    const ignored = this.journal.settings.ignoredCinemaMerges ?? []
    const venues = this.desk?.venues ?? []
    return (this.desk?.proposals ?? []).filter((p: Proposal): boolean => {
      if (ignored.includes(p.id)) { return false }
      if (!ignored.includes(p.id.slice(p.region.length + 1))) { return true }
      return venues.some((v: Venue): boolean => v.region !== p.region && p.names.includes(v.name))
    })
  }

  @Computed
  get current(): Venue | undefined { return this.byKey.get(this.journal.selectedCinema) }

  private mapBack(): boolean {
    if (keyboardOpen(this.getUIContext())) {
      this.getUIContext().getFocusController().clearFocus()
      return true
    }
    if (this.localBack && this.localBack()) { return true }
    if (this.full) { this.full = false; return true }
    if (this.city) { this.city = ''; return true }
    return false
  }

  @Builder
  mapButton(symbol: Resource, tag: string, caption: string, act: () => void) {
    Row() {
      SymbolGlyph(symbol).fontSize(20).fontColor([$r('sys.color.icon_primary')]).accessibilityLevel('no')
    }.width(44).height(44).justifyContent(FlexAlign.Center).borderRadius(22)
    .attributeModifier(new TitleMaterial(this.journal.motionReduced, $r('app.color.map_tint'))).id(tag).accessibilityText(caption).onClick(act)
  }

  @Builder
  mapTitle() {
    Column() {
      Row({ space: 10 }) {
        this.mapButton($r('sys.symbol.chevron_backward'), 'mapBack',
          this.full ? '退出全屏' : this.city ? '全部城市' : '返回', (): void => {
            if (!this.mapBack()) { this.journal.back() }
          })
        Row() {
          if (this.city) {
            Row() {
              Text(this.city).fontSize(15).fontColor($r('sys.color.font_primary')).fontWeight(FontWeight.Bold)
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).id('cityCaption')
            }.padding({ left: 16, right: 16 }).height(44).borderRadius(22)
            .attributeModifier(new TitleMaterial(this.journal.motionReduced, $r('app.color.map_tint')))
            .onClick((): void => { this.fitMap++ })
          }
        }.layoutWeight(1).justifyContent(FlexAlign.Center)
        this.mapButton(this.full ? $r('sys.symbol.xmark') : $r('sys.symbol.arrow_up_left_and_arrow_down_right'),
          'fullMap', this.full ? '退出全屏' : '全屏地图', (): void => { this.full = !this.full })
        if (!this.city) {
          this.mapButton($r('sys.symbol.arrow_clockwise'), 'fitMap', '显示全部城市', (): void => { this.fitMap++ })
        }
      }.height(mapTitleHeight).width('100%').padding({ left: 14, right: 14 })
    }.padding(this.journal.insets.topAndSides).width('100%')
  }

  build() {
    NavDestination() {
      Column() {
        if (!this.desk) {
          LoadingProgress().width(32).height(32).color(accent).margin({ top: 60 })
        } else if (this.page === 'cinemas') {
          CinemaOverview({ journal: this.journal, desk: this.desk, byKey: this.byKey, proposals: this.pending,
            filter: this.filter, update: (f: VenueFilter): void => { this.filter = f; this.refresh() },
            registerStep: (fn?: () => boolean): void => { this.localBack = fn } })
        } else if (this.page === 'merges') {
          MergeList({ journal: this.journal, suggestions: this.pending, byKey: this.byKey })
        } else if (this.page === 'changeCinema' && this.journal.venueTask) {
          CinemaChange({ journal: this.journal, task: this.journal.venueTask, desk: this.desk,
            registerStep: (fn?: () => boolean): void => { this.localBack = fn } })
        } else if (this.page === 'footprints') {
          Footprints({ journal: this.journal, desk: this.desk, byKey: this.byKey, cityName: this.city, full: this.full, fitRequest: this.fitMap,
            setFull: (value: boolean): void => { this.full = value }, enter: (next: string): void => { this.city = next },
            registerStep: (fn?: () => boolean): void => { this.localBack = fn } })
        } else if (!this.current) {
          ToolHeader({ journal: this.journal, caption: '影院详情' })
          Text('这家影院已没有记录').fontColor(muted).margin(24)
        } else if (this.page === 'location') {
          LocationPage({ journal: this.journal, venue: this.current, desk: this.desk })
        } else {
          CinemaDetail({ journal: this.journal, venue: this.current })
        }
      }.width('100%').height('100%').constraintSize({ maxWidth: this.page === 'footprints' ? '100%' : 900 })
      .padding(this.page === 'footprints' ? 0 : this.journal.insets.topAndSides)
    }.title({ builder: this.mapTitle, height: this.journal.insets.top + mapTitleHeight }, floatingTitle)
    .hideTitleBar(this.page !== 'footprints').hideBackButton(true).backgroundColor(paper)
    .onBackPressed((): boolean => this.mapBack())
    .systemTransition(this.journal.pageTransition)
    .attributeModifier(new PageFocus(this.journal.openForms > 0))
  }
}

@ComponentV2
struct VenueStat {
  @Require @Param valueText: string
  @Require @Param labelText: string
  @Param big: boolean = false
  @Param dateLabel: boolean = false

  build() {
    Column({ space: 3 }) {
      Text(this.valueText).fontSize(this.big ? 35 : this.dateLabel ? 13 : 24)
        .fontFamily(this.dateLabel ? mono : serif).fontColor(ink)
        .fontWeight(this.dateLabel ? FontWeight.Medium : FontWeight.Normal).maxLines(1)
        .minFontSize(11).maxFontSize(this.big ? 35 : this.dateLabel ? 13 : 24)
      Text(this.labelText).fontColor(muted).fontSize(11)
    }
  }
}

@ComponentV2
struct VenueRow {
  @Require @Param venue: Venue
  @Param choose: boolean = false
  @Param chosen: boolean = false

  build() {
    Row({ space: 12 }) {
      VenueMark({ venue: this.venue })
      Column({ space: 4 }) {
        Text(this.venue.unknown ? '没填影院' : this.venue.name).fontSize(15).fontColor(ink)
          .fontWeight(FontWeight.Bold).textOverflow({ overflow: TextOverflow.Ellipsis }).maxLines(2)
        Text((this.venue.region || '没填城市') + ' · 最近 ' + this.venue.lastDate).fontSize(12).fontColor(muted)
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      if (this.choose) {
        Text(this.chosen ? '◉' : '○').fontSize(22).fontColor(this.chosen ? accent : muted)
      } else {
        VenueStat({ valueText: this.venue.ids.length.toString(), labelText: '场' })
      }
    }.width('100%').padding({ left: 14, right: 14, top: 10, bottom: 10 }).backgroundColor(surface)
  }
}

@ComponentV2
struct PillChoice {
  @Require @Param caption: string
  @Require @Param active: boolean
  @Param count: number = 0
  build() {
    Row({ space: 6 }) {
      Text(this.caption).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.active ? Color.Black : ink)
      if (this.count) { Text(this.count.toString()).fontSize(11).fontColor(this.active ? '#694212' : muted) }
    }.padding({ left: 13, right: 13, top: 6, bottom: 6 }).backgroundColor(this.active ? amber : surface).borderRadius(22)
      .border({ color: this.active ? amber : line, width: 0.7 }).accessibilitySelected(this.active)
      .margin({ top: 5, bottom: 5 })
  }
}

@ComponentV2
struct CinemaOverview {
  @Require @Param journal: Journal
  @Require @Param desk: VenueDesk
  @Require @Param byKey: Map<string, Venue>
  @Require @Param proposals: Proposal[]
  @Require @Param filter: VenueFilter
  @Event update: (filter: VenueFilter) => void = () => {}
  @Event registerStep: (fn?: () => boolean) => void = () => {}
  @Local private searching: boolean = false
  @Local compact: boolean = false

  private closeSearchStep = (): boolean => {
    if (!this.searching) { return false }
    this.searching = false
    this.getUIContext().getFocusController().clearFocus()
    if (this.filter.query) { this.select(this.filter.region, this.filter.chain, this.filter.sort, '') }
    return true
  }

  aboutToAppear(): void { this.registerStep(this.closeSearchStep) }
  aboutToDisappear(): void { this.registerStep(undefined) }

  private select(city?: string, chain?: string, sort?: string, term?: string): void {
    this.update({ region: city, chain: chain, sort: sort ?? this.filter.sort, query: term ?? this.filter.query })
  }

  private selectCity(city?: string): void {
    const chain = this.filter.chain
    const keep = chain && this.desk.venues.some((v: Venue): boolean =>
      !v.unknown && (city === undefined || v.region === city) && v.chain === chain)
    this.select(city, keep ? chain : undefined)
  }

  private options(): MenuElement[] {
    const f = this.filter
    return [
      { value: '去的次数', action: (): void => this.select(f.region, f.chain, 'visits') },
      { value: '最近去过', action: (): void => this.select(f.region, f.chain, 'recent') },
      { value: '影院名称', action: (): void => this.select(f.region, f.chain, 'name') },
      { value: this.searching ? '关闭搜索' : '搜索影院', action: (): void => {
        this.searching = !this.searching
        if (!this.searching) { this.select(f.region, f.chain, f.sort, '') }
      } },
      { value: '观影地图', action: (): void => this.journal.panel('footprints') }
    ]
  }

  @Builder
  favourite() {
    Row({ space: 13 }) {
      VenueMark({ venue: this.desk.venues[0], side: 49 })
      Column({ space: 3 }) {
        SmallLabel({ caption: '最常去', tint: amber })
        Text(this.desk.venues[0].name).fontSize(17).fontWeight(FontWeight.Bold).fontColor(Color.White)
        Text(this.desk.venues[0].ids.length + ' 场 · 从 ' + this.desk.venues[0].firstDate.slice(0, 7) + ' 起').fontSize(12).fontColor('#CAFFFFFF')
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      Chevron({ tint: '#B8FFFFFF' })
    }.width('100%').padding(16).borderRadius(17).id('mostVisited')
      .linearGradient({ direction: GradientDirection.Right, colors: [['#1869AB', 0], ['#234567', .5], ['#1C1B1A', 1]] })
      .shadow({ radius: 12, color: '#22000000', offsetY: 6 }).onClick((): void => this.journal.cinema(this.desk.venues[0].key))
  }

  @Computed
  get summary(): string {
    if (!this.proposals.length) {
      return this.journal.settings.ignoredCinemaMerges?.length ? '恢复已忽略的建议' : '没发现重复影院，点进任意影院也可手动改名或并入'
    }
    const same = this.proposals.filter((group: Proposal): boolean => group.reason === 'sameName').length
    const similar = this.proposals.length - same
    const descriptions: string[] = []
    if (same) { descriptions.push(same + ' 组只差写法') }
    if (similar) { descriptions.push(similar + ' 组名字相近') }
    return descriptions.join(' · ') + '，确认后合并'
  }

  @Builder
  suggestions() {
    Row({ space: 12 }) {
      Image($r('app.media.action_merge')).width(38).height(38).padding(9)
        .colorFilter(iconColor(this.getUIContext(), (themeColor(this.getUIContext(), ink) & 255) > 128 ? 0xFF2DD4BF : 0xFF0F766E))
        .backgroundColor('#24158D81').borderRadius(11)
      Column({ space: 3 }) {
        Text('影院合并与纠错').fontColor(ink).fontWeight(FontWeight.Bold).fontSize(15)
        Text(this.summary).fontColor(muted).fontSize(12).lineHeight(17)
        if (this.compact && this.proposals.length) {
          Text(this.proposals.length + ' 处待确认').fontSize(12).fontWeight(FontWeight.Bold).fontColor(accent)
        }
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      if (!this.compact && this.proposals.length) {
        Text(this.proposals.length + ' 处待确认').fontSize(11).fontColor(Color.Black).fontWeight(FontWeight.Bold)
          .padding({ left: 9, right: 9, top: 4, bottom: 4 }).borderRadius(14).backgroundColor(amber)
      }
      Chevron().opacity(0.65)
    }.width('100%').backgroundColor(surface).borderRadius(17).padding(14).margin({ top: 12 }).id('mergeList')
      .onClick((): void => this.journal.panel('merges'))
      .onAreaChange((previous: Area, area: Area): void => {
        const scale = (this.getUIContext().getHostContext() as common.UIAbilityContext).config.fontSizeScale ?? 1
        this.compact = Number(area.width) - 28 < 291 * scale
      })
  }

  @Builder
  choices() {
    Scroll() {
      Row({ space: 6 }) {
        PillChoice({ caption: '全部城市', active: this.filter.region === undefined }).id('allCities')
          .onClick((): void => this.selectCity())
        Repeat<Footprint>(this.desk.cities).each((c: RepeatItem<Footprint>) => {
          PillChoice({ caption: c.item.name, count: c.item.keys.length, active: this.filter.region === c.item.name })
            .id('city-' + c.item.name).onClick((): void => this.selectCity(c.item.name))
        })
        if (this.desk.unassigned) {
          PillChoice({ caption: '没填城市', active: this.filter.region === '', count: this.desk.unassigned })
            .id('noCity').onClick((): void => this.selectCity(''))
        }
      }
    }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).align(Alignment.Start).width('100%').margin({ top: 10 })
    Scroll() {
      Row({ space: 6 }) {
        PillChoice({ caption: '全部院线', active: !this.filter.chain }).id('allChains')
          .onClick((): void => this.select(this.filter.region))
        Repeat<Frequency>(this.desk.chains).each((c: RepeatItem<Frequency>) => {
          PillChoice({ caption: c.item.label, active: c.item.label === this.filter.chain, count: c.item.count })
            .id('chain-' + c.item.label).onClick((): void => this.select(this.filter.region, this.filter.chain === c.item.label ? undefined : c.item.label))
        })
      }
    }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).align(Alignment.Start).width('100%')
  }

  build() {
    Column() {
      ToolHeader({ journal: this.journal, caption: '影院总览', menuItems: this.options(), backStep: this.closeSearchStep })
      if (this.searching) {
        QueryField({ keyName: 'venueQuery', prompt: '影院名或城市', currentText: this.filter.query ?? '',
          update: (s: string): void => this.select(this.filter.region, this.filter.chain, this.filter.sort, s) })
      }
      List() {
        ListItem() {
          Column() {
            Row({ space: 34 }) {
              VenueStat({ valueText: this.desk.count.toString(), labelText: '家影院', big: true })
              VenueStat({ valueText: this.desk.cities.length.toString(), labelText: '座城市', big: true })
                .id('venueMap').onClick((): void => this.journal.panel('footprints'))
              VenueStat({ valueText: this.desk.chainCount.toString(), labelText: '个院线', big: true })
            }.width('100%').margin({ top: 6, bottom: 16 })
            if (this.desk.count && !this.filter.query && this.filter.region === undefined && !this.filter.chain) {
              this.favourite()
            }
            this.suggestions()
            this.choices()
          }.width('100%')
        }
        Repeat<VenueGroup>(this.desk.groups).each((g: RepeatItem<VenueGroup>) => {
          ListItem() {
            Column() {
              Row() {
                Text(g.item.label).fontColor(ink).fontSize(21).fontWeight(FontWeight.Bold).layoutWeight(1)
                Text(g.item.visits + ' 场').fontSize(12).fontColor(muted)
              }.width('100%').margin({ top: 20, bottom: 10 })
              Column() {
                Repeat<string>(g.item.keys).each((k: RepeatItem<string>) => {
                  if (this.byKey.has(k.item)) {
                    if (k.index > 0) { Divider().color(line).margin({ left: 68 }) }
                    VenueRow({ venue: this.byKey.get(k.item)! }).id('cinemaRow-' + this.byKey.get(k.item)!.ids[0])
                      .onClick((): void => this.journal.cinema(k.item))
                  }
                }).key((s: string): string => s)
              }.width('100%').borderRadius(17).clip(true).backgroundColor(surface)
            }.width('100%')
          }
        })
        if (!this.desk.groups.length) {
          ListItem() {
            Column({ space: 10 }) {
              Text(this.desk.venues.length ? '没有符合条件的影院' : '记下看电影的地方，就能按城市或院线筛选。')
                .fontColor(muted).fontSize(15)
              if (this.desk.venues.length) {
                Button('显示全部影院').fontColor(accent).backgroundColor(Color.Transparent).onClick((): void => this.update({}))
              }
            }.width('100%').margin({ top: 26 })
          }
        }
      }.width('100%').layoutWeight(1).padding({ left: 20, right: 20 }).contentEndOffset(this.journal.insets.bottom + 36).id('venueList')
    }.width('100%').height('100%')
  }
}

@ComponentV2
struct MergeCard {
  @Require @Param journal: Journal
  @Require @Param proposal: Proposal
  @Require @Param byKey: Map<string, Venue>
  @Local private chosen: string = ''
  @Local stacked: boolean = false

  @Computed
  get venues(): Venue[] {
    const prefix = this.proposal.region + '\n'
    return this.proposal.names.map((name: string): Venue => this.byKey.get(prefix + name)!)
  }

  aboutToAppear(): void { this.chosen = this.proposal.names[0] }

  build() {
    Column({ space: 14 }) {
      Text(this.proposal.reason === 'sameName' ? '只有全半角或标点不同' : '同一院线，店名相近')
        .fontWeight(FontWeight.Bold).fontSize(14).fontColor(accent)
      Repeat<Venue>(this.venues).each((v: RepeatItem<Venue>) => {
        if (v.index > 0) { Divider().color(line) }
        Row({ space: 9 }) {
          Stack() {
            if (this.chosen === v.item.name) {
              Image($r('app.media.action_check')).colorFilter(iconColor(this.getUIContext(), onAccent)).width(12).height(12)
            }
          }.width(20).height(20).borderRadius(10)
          .border({ width: 1.6, color: this.chosen === v.item.name ? accent : muted })
          .backgroundColor(this.chosen === v.item.name ? accent : Color.Transparent)
          Column({ space: 4 }) {
            Text(v.item.name).fontWeight(FontWeight.Bold).fontSize(16).fontColor(ink)
            Text((v.item.region || '没填城市') + ' · ' + v.item.ids.length + ' 场 · ' + v.item.firstDate.slice(0, 7) + ' – ' + v.item.lastDate.slice(0, 7))
              .fontColor(muted).fontSize(12)
          }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        }.width('100%').accessibilitySelected(this.chosen === v.item.name).id('keep-' + v.item.ids[0]).onClick((): void => { this.chosen = v.item.name })
      })
      Flex({ direction: this.stacked ? FlexDirection.Column : FlexDirection.Row }) {
        Button('合并为所选').fontSize(15).fontColor(onAccent).backgroundColor(accent).height(48)
          .width(this.stacked ? '100%' : 'calc(50% - 4vp)').id('propose-' + this.venues[0].ids[0]).onClick((): void => {
            const v = this.byKey.get(this.proposal.region + '\n' + this.chosen)
            if (v) { this.journal.reviseCinema(v, '合并影院', this.proposal.names) }
          })
        Button('不是同一家').fontColor(accent).fontSize(14).backgroundColor('#20B45309').height(48)
          .width(this.stacked ? '100%' : 'calc(50% - 4vp)').margin({ left: this.stacked ? 0 : 8, top: this.stacked ? 8 : 0 })
          .id('ignore-' + this.venues[0].ids[0]).onClick((): void => this.journal.ignoreCinema(this.proposal.id))
      }.width('100%').height(this.stacked ? 104 : 48)
    }.width('100%').padding(16).alignItems(HorizontalAlign.Start).borderRadius(17).backgroundColor(surface)
    .onAreaChange((previous: Area, area: Area): void => {
      const scale = (this.getUIContext().getHostContext() as common.UIAbilityContext).config.fontSizeScale ?? 1
      this.stacked = Number(area.width) - 32 < 258 * scale
    })
  }
}

@ComponentV2
struct MergeList {
  @Require @Param journal: Journal
  @Require @Param suggestions: Proposal[]
  @Require @Param byKey: Map<string, Venue>

  build() {
    Column() {
      ToolHeader({ journal: this.journal, caption: '影院合并与纠错' })
      List({ space: 14 }) {
        ListItem() {
          Text('这些影院名可能是同一家。选一个要保留的名字合并，其余名字的记录都会改成它，并同步到其他设备。')
            .fontColor(muted).fontSize(14).lineHeight(21).width('100%')
        }
        if (!this.suggestions.length) {
          ListItem() {
            EmptyState({ headline: '没有待确认的影院', detail: '如需改名或并入，请在影院详情页打开右上角菜单。' })
          }
        }
        Repeat<Proposal>(this.suggestions).each((p: RepeatItem<Proposal>) => {
          ListItem() { MergeCard({ journal: this.journal, proposal: p.item, byKey: this.byKey }) }
        }).key((p: Proposal): string => p.id)
        if (this.journal.settings.ignoredCinemaMerges?.length) {
          ListItem() {
            Button('恢复忽略的建议').fontColor(accent).backgroundColor(Color.Transparent)
              .id('restoreMerges').onClick((): void => this.journal.ignoreCinema())
          }
        }
      }.layoutWeight(1).width('100%').padding({ top: 20, left: 20, right: 20 })
      .contentEndOffset(this.journal.insets.bottom + 20)
    }.width('100%').height('100%')
  }
}

interface FilmRow {
  year: number
  movies: Film[]
}

@ComponentV2
struct VenueFrequencies {
  @Require @Param title: string
  @Require @Param values: Frequency[]

  private brandTint(tint: string | null): number {
    const ui = this.getUIContext()
    if (!tint) { return themeColor(ui, muted) }
    const rgb = parseInt(tint.slice(1), 16)
    if ((themeColor(ui, ink) & 255) > 128) { return 0xFF000000 + rgb }
    const channel = (shift: number): number => Math.round(((rgb >> shift) & 255) * 0.62)
    return 0xFF000000 + channel(16) * 65536 + channel(8) * 256 + channel(0)
  }

  @Builder
  mark(name: string, color: number, heightVp: number) {
    if (logos.has(name)) {
      Image(logos.get(name)!.source).objectFit(ImageFit.Contain).height(heightVp)
        .width(Math.min(94, logos.get(name)!.ratio * heightVp)).flexShrink(1)
        .fillColor(color).renderMode(ImageRenderMode.Template)
        .colorFilter(iconColor(this.getUIContext(), color))
    }
  }

  @Builder
  entry(item: Frequency) {
    Row({ space: 6 }) {
      if (!item.logo && !item.sounds.length) {
        Row().width(6).height(6).backgroundColor(this.brandTint(item.tint)).borderRadius(3)
        Text(item.caption ?? item.label).fontColor(ink).fontSize(13).flexShrink(1)
      } else {
        if (item.logo) { this.mark(item.logo, this.brandTint(item.tint), 12) }
        if (item.caption) {
          Text(item.caption).fontSize(12.5).fontWeight(FontWeight.Medium)
            .fontColor(this.brandTint(item.tint)).flexShrink(1)
        }
        ForEach(item.sounds, (sound: SoundMark) => {
          this.mark(sound.logo, this.brandTint(sound.tint), 10)
        }, (sound: SoundMark): string => sound.logo)
      }
      Text('×' + item.count).fontColor(muted).fontSize(11).fontFamily(mono)
    }.backgroundColor(surface).borderRadius(14).margin({ right: 7, bottom: 6 })
      .constraintSize({ minHeight: 30 }).padding({ left: 11, right: 11, top: 5, bottom: 5 })
      .accessibilityGroup(true).accessibilityText(this.title + ' ' + item.label + '，' + item.count + ' 场')
  }

  build() {
    if (this.values.length) {
      SmallLabel({ caption: this.title }).margin({ top: 21, bottom: 10 })
      Flex({ wrap: FlexWrap.Wrap }) {
        Repeat<Frequency>(this.values).each((f: RepeatItem<Frequency>) => {
          this.entry(f.item)
        })
      }.width('100%')
    }
  }
}

@ComponentV2
struct CinemaDetail {
  @Require @Param journal: Journal
  @Require @Param venue: Venue
  @Local private widthVp: number = 400
  @Local private scaleFactor: number = 1
  private scroller: Scroller = new Scroller()
  private anchor: GridAnchor = new GridAnchor(this.scroller)

  @Computed
  get movies(): Film[] {
    return this.venue.ids.filter((id: string): boolean => this.journal.byId.has(id))
      .map((id: string): Film => this.journal.byId.get(id)!)
  }

  @Computed
  get grid(): TileLayout { return new TileLayout(this.widthVp, false, this.scaleFactor, this.journal.posterColumns) }

  @Computed
  get rows(): FilmRow[] {
    const list: FilmRow[] = []
    let current: FilmRow = { year: 0, movies: [] }
    for (const movie of this.movies) {
      if (movie.viewingYear !== current.year || current.movies.length >= this.grid.columns) {
        current = { year: movie.viewingYear, movies: [] }
        list.push(current)
      }
      current.movies.push(movie)
    }
    return list
  }

  private menu(): MenuElement[] {
    const options: MenuElement[] = []
    const names: string[] = this.venue.unknown ? ['修改影院名', '并入其他影院'] : ['修改影院名', '并入其他影院', '修改城市']
    names.forEach((name: string): void => {
      options.push({ value: name, action: (): void => this.journal.reviseCinema(this.venue, name) })
    })
    return options
  }

  private locationLabel(): string {
    if (this.venue.unknown) { return '补填影院名' }
    if (!this.venue.region) { return '补填所在城市' }
    return this.venue.correction ? '已校正 · 查看或更改位置' : '查看或校正影院位置'
  }

  @Builder
  header() {
    Column() {
      Row({ space: 14 }) {
        VenueMark({ venue: this.venue, side: 60 })
        Column({ space: 6 }) {
          Text(this.venue.unknown ? '没填影院' : this.venue.name).fontWeight(FontWeight.Bold).fontSize(23).fontColor(ink)
          Row({ space: 8 }) {
            if (!this.venue.unknown) { PrintBadge({ caption: this.venue.chain, tint: '#B45309' }) }
            PrintBadge({ caption: this.venue.region || '没填城市' })
          }
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      }.width('100%')
      Row({ space: 6 }) {
        Image($r('app.media.action_map')).width(19).height(19).colorFilter(iconColor(this.getUIContext(), accent))
        Text(this.locationLabel()).fontSize(16).fontColor(accent)
      }.height(48)
        .margin({ top: 7, bottom: 7 }).id('locate').onClick((): void => {
          if (this.venue.unknown) { this.journal.reviseCinema(this.venue, '修改影院名') }
          else if (!this.venue.region) { this.journal.reviseCinema(this.venue, '修改城市') }
          else { this.journal.panel('location') }
        })
      Column({ space: 12 }) {
        if (this.widthVp - 60 < this.scaleFactor * (225 + 13 * this.venue.spend.length + 15 * this.venue.ids.length.toString().length)) {
          Row() {
            VenueStat({ valueText: this.venue.ids.length.toString(), labelText: '场' }).layoutWeight(1)
            if (this.venue.spend) { VenueStat({ valueText: this.venue.spend, labelText: '花费' }).layoutWeight(1) }
          }.width('100%')
          Divider().color(line)
          Row() {
            VenueStat({ valueText: this.venue.firstDate, labelText: '第一次来', dateLabel: true }).layoutWeight(1)
            VenueStat({ valueText: this.venue.lastDate, labelText: '最近一次', dateLabel: true }).layoutWeight(1)
          }.width('100%')
        } else {
          Row() {
            VenueStat({ valueText: this.venue.ids.length.toString(), labelText: '场' }).layoutWeight(0.65)
            Divider().vertical(true).height(32).color(line)
            VenueStat({ valueText: this.venue.firstDate, labelText: '第一次来', dateLabel: true }).layoutWeight(1.2)
            Divider().vertical(true).height(32).color(line)
            VenueStat({ valueText: this.venue.lastDate, labelText: '最近一次', dateLabel: true }).layoutWeight(1.2)
            if (this.venue.spend) {
              Divider().vertical(true).height(32).color(line)
              VenueStat({ valueText: this.venue.spend, labelText: '花费' }).layoutWeight(0.95)
            }
          }.width('100%')
        }
      }.width('100%').padding({ left: 8, right: 8, top: 15, bottom: 15 }).backgroundColor(surface).borderRadius(17)
      VenueFrequencies({ title: '特效厅', values: this.venue.specials })
      VenueFrequencies({ title: '制式', values: this.venue.formats })
      VenueFrequencies({ title: '影厅', values: this.venue.halls })
      Row({ space: 9 }) {
        SmallLabel({ caption: '在这里看过的电影' })
        SmallLabel({ caption: this.movies.length + ' 场', tint: accent })
      }.margin({ top: 20 }).id('venueVisitCount')
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  aboutToAppear(): void {
    this.journal.registerReveal('cinema', this.revealSource)
  }

  aboutToDisappear(): void {
    this.anchor.save('')
    this.journal.unregisterReveal('cinema', this.revealSource)
  }

  @Monitor('widthVp', 'scaleFactor', 'journal.posterColumns')
  reposition(): void {
    this.journal.keepDetailVisible(this.anchor, 'venue-')
    if (!this.anchor.id) { return }
    const row = this.rows.findIndex((r: FilmRow): boolean => r.movies.some((f: Film): boolean => f.record.id === this.anchor.id))
    if (row >= 0) { this.anchor.restore(this.getUIContext(), row + 1, this.grid) }
  }

  private revealSource = (id: string): boolean => {
    const rowIdx = this.rows.findIndex((row: FilmRow): boolean => row.movies.some((f: Film): boolean => f.record.id === id))
    if (rowIdx < 0) { return false }
    return minimalRevealScroll(this.getUIContext(), this.scroller, 'venue-' + id, 'cinemaRecords')
  }

  build() {
    Column() {
      ToolHeader({ journal: this.journal, caption: '', menuTag: 'cinemaMenu', menuItems: this.menu() })
      List({ scroller: this.scroller }) {
        ListItem() { this.header() }
        Repeat<FilmRow>(this.rows).each((row: RepeatItem<FilmRow>) => {
          ListItem() {
            Column() {
              if (!row.index || row.item.year !== this.rows[row.index - 1].year) {
                Row({ space: 9 }) {
                  Text(row.item.year.toString()).fontSize(29).fontColor(ink).fontFamily(serif)
                  Text(this.movies.filter((item: Film): boolean => item.viewingYear === row.item.year).length + ' 场')
                    .fontSize(12).fontColor(muted).margin({ bottom: 4 })
                }.alignItems(VerticalAlign.Bottom).margin({ top: 14, bottom: 10 })
              }
              Row({ space: this.grid.gap }) {
                Repeat<Film>(row.item.movies).each((film: RepeatItem<Film>) => {
                  PosterTile({ film: film.item, marker: 'venue-' + film.item.record.id,
                    lifted: this.journal.lifting === 'venue-' + film.item.record.id, tileWidth: this.grid.tile })
                    .accessibilityGroup(true).accessibilityText(spokenSummary(film.item))
                    .id('result-' + film.item.record.id).onClick((): void => this.journal.open(film.item, this.movies, 'venue-', 'cinema'))
                }).key((film: Film): string => film.record.id)
              }.alignItems(VerticalAlign.Top)
            }.alignItems(HorizontalAlign.Start).width('100%').margin({ bottom: 14 })
          }
        })
      }.layoutWeight(1).width('100%').padding({ left: this.grid.margin, right: this.grid.margin, top: 6 })
      .contentEndOffset(this.journal.insets.bottom + 28).id('cinemaRecords')
      .onScrollIndex((first: number): void => { this.anchor.first = first })
      .onDidScroll((_dy: number, state: ScrollState): void => this.anchor.track(state))
      .onScrollStop((): void => this.anchor.settle(this.rows[this.anchor.first - 1]?.movies[0]?.record.id ?? ''))
    }.width('100%').height('100%').onAreaChange((old: Area, area: Area): void => {
      this.widthVp = Number(area.width)
      this.scaleFactor = Math.max(1, (this.getUIContext().getHostContext() as common.UIAbilityContext).config.fontSizeScale ?? 1)
    })
  }
}

@ComponentV2
struct CinemaChange {
  @Require @Param journal: Journal
  @Require @Param task: VenueTask
  @Require @Param desk: VenueDesk
  @Event registerStep: (fn?: () => boolean) => void = () => {}
  @Local private region: string = ''
  @Local private target: string = ''
  @Local private term: string = ''
  @Local private preview?: CinemaPreview
  @Local private reviewing: boolean = false
  private request: number = 0

  @Computed
  get city(): boolean { return this.task.change === '修改城市' }

  @Computed
  get combining(): boolean { return this.task.change === '并入其他影院' }

  @Computed
  get names(): string[] {
    return this.city ? this.desk.cities.map((c: Footprint): string => c.name)
      .filter((name: string): boolean => name !== this.task.venue.region) :
      this.task.names.filter((name: string): boolean => !!name && name !== '?')
  }

  @Computed
  get otherVenues(): Venue[] {
    return this.desk.venues.filter((v: Venue): boolean => !v.unknown && v.key !== this.task.venue.key &&
      v.region === this.task.venue.region && v.name.toLowerCase().includes(this.term.trim().toLowerCase()))
  }

  private reviewStep = (): boolean => {
    if (!this.reviewing) { return false }
    this.reviewing = false
    return true
  }

  aboutToAppear(): void {
    this.registerStep(this.reviewStep)
    this.region = this.task.venue.region
    this.target = this.combining || this.task.venue.unknown ? '' : this.task.venue.name
    this.refresh()
  }

  aboutToDisappear(): void { this.registerStep(undefined) }

  private edit(): CinemaEdit {
    return { action: 'changeCinema', names: this.task.names, city: this.task.venue.region, target: this.target, region: this.region }
  }

  private change(value: string): void {
    if (this.city) { this.region = value } else { this.target = value }
    this.refresh()
  }

  @Monitor('journal.library')
  async refresh(): Promise<void> {
    const seq = ++this.request
    this.preview = undefined
    if (!this.target.trim()) { return }
    try {
      const preview = await this.journal.cinemaPreview(this.edit())
      if (seq === this.request) { this.preview = preview }
    } catch {
      if (seq === this.request) { this.journal.problem = '暂时无法预览变更。' }
    }
  }

  @Builder
  selection() {
    Text(this.task.names.join('  ·  ') || '没填影院').width('100%').fontSize(17).fontColor(ink).fontWeight(FontWeight.Bold)
      .padding({ left: 20, right: 20, top: 12, bottom: 12 })
    if (this.combining) {
      QueryField({ keyName: 'chooseVenue', prompt: '在同城影院中查找', currentText: this.term,
        update: (s: string): void => { this.term = s } })
      List() {
        if (!this.otherVenues.length) { ListItem() { Text('没有找到同城影院').fontColor(muted) } }
        Repeat<Venue>(this.otherVenues).each((v: RepeatItem<Venue>) => {
          ListItem() {
            VenueRow({ venue: v.item, choose: true, chosen: this.target === v.item.name })
              .id('mergeInto-' + v.item.ids[0]).onClick((): void => {
                this.getUIContext().getFocusController().clearFocus()
                this.change(v.item.name)
              })
          }
        })
      }.layoutWeight(1).width('100%').padding(16)
    } else {
      Scroll() {
        Column({ space: 10 }) {
          SettingField({ caption: this.city ? '所在城市' : '保留的影院名称', keyName: 'newVenueValue',
            currentText: this.city ? this.region : this.target, update: (s: string): void => this.change(s) })
            .backgroundColor(surface).borderRadius(14)
          Flex({ wrap: FlexWrap.Wrap }) {
            Repeat<string>(this.names).each((s: RepeatItem<string>) => {
              PillChoice({ caption: s.item, active: (this.city ? this.region : this.target) === s.item })
                .margin({ right: 6 }).id('use-' + s.item).onClick((): void => this.change(s.item))
            }).key((s: string): string => s)
          }.width('100%')
          if (this.city && this.task.venue.region && !this.region.trim()) {
            Text('留空将移出观影地图。').fontSize(14).fontColor(muted)
          }
        }.width('100%').padding({ left: 20, right: 20 }).alignItems(HorizontalAlign.Start)
      }.layoutWeight(1).width('100%').align(Alignment.Top)
    }
  }

  @Builder
  affected(p: CinemaPreview) {
    List({ space: 10 }) {
      ListItem() {
        Column({ space: 6 }) {
          Text(p.target).fontColor(ink).fontSize(22).fontWeight(FontWeight.Bold)
          Text((p.region || '没填城市') + ' · 共 ' + p.total + ' 场').fontColor(accent).fontSize(16)
          if (p.existing) {
            Text('目标影院已有 ' + p.existing + ' 场，原记录保留。').fontColor(ink).fontSize(14)
          }
          if (p.movesLocation) {
            Text(p.keepsLocation ? '两边都已校正，将保留目标影院的位置。' : '校正位置将一同迁移。').fontSize(14).fontColor(accent)
          }
          SmallLabel({ caption: '将修改 ' + p.ids.length + ' 场' }).margin({ top: 15 })
        }.alignItems(HorizontalAlign.Start).width('100%')
      }
      Repeat<string>(p.ids).each((id: RepeatItem<string>) => {
        ListItem() {
          Row({ space: 10 }) {
            if (this.journal.byId.has(id.item)) {
              Poster({ film: this.journal.byId.get(id.item)!, posterWidth: 36, corner: 5, lift: 2 })
              Column({ space: 5 }) {
                Text(this.journal.byId.get(id.item)!.record.title).fontColor(ink).fontWeight(FontWeight.Bold).fontSize(16)
                Text(this.journal.byId.get(id.item)!.record.date + ' · ' + this.journal.byId.get(id.item)!.record.cinema)
                  .fontSize(12).fontColor(muted)
              }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            }
          }.width('100%').backgroundColor(surface).padding(12).borderRadius(14)
        }
      }).key((id: string): string => id)
    }.width('100%').layoutWeight(1).padding(20).id('affected')
  }

  build() {
    Column() {
      ToolHeader({ journal: this.journal, caption: this.reviewing ? '确认变更' : this.task.change, backStep: this.reviewStep })
      if (!this.reviewing) { this.selection() }
      else if (this.preview) { this.affected(this.preview) }
      else { Blank() }
      Row({ space: 10 }) {
        if (this.reviewing) {
          Button('再修改').fontColor(accent).backgroundColor(Color.Transparent)
            .onClick((): void => { this.reviewing = false })
        }
        Button(this.reviewing ? '确认修改 ' + (this.preview?.ids.length ?? 0) + ' 场' : '查看受影响的场次')
          .layoutWeight(1).backgroundColor(accent).fontColor(onAccent).height(48).fontSize(16)
          .id(this.reviewing ? 'commitCinema' : 'previewCinema').enabled(!this.journal.busy && !!this.preview?.ids.length)
          .onClick((): void => {
            this.getUIContext().getFocusController().clearFocus()
            if (this.preview && this.reviewing) { this.journal.changeCinema(this.edit(), this.preview) }
            else { this.reviewing = true }
          })
      }.padding({ top: 16, bottom: this.journal.insets.bottom + 16, left: 16, right: 16 }).width('100%')
    }.width('100%').height('100%')
  }
}
