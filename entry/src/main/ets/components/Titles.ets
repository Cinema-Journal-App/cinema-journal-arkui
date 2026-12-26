import { Journal } from '../model/Journal'
import { Film } from '../model/Library'
import { TitleDesk, TitleChange, TitleSummary, TitleFix, TitleReview } from '../model/Discovery'
import { accent, EmptyState, iconColor, ink, line, muted, onAccent, paper, surface } from './Design'
import { QueryField, ToolHeader } from './DiscoveryParts'
import { Poster } from './Poster'
import { RouteMotion, motionFor } from '../model/RouteMotion'

@Styles
function titleCard() {
  .width('100%').padding(15).backgroundColor(surface).borderRadius(16).border({ width: 1, color: line })
}

@ComponentV2
struct FixGroup {
  @Require @Param journal: Journal
  @Require @Param fix: TitleFix
  @Require @Param summaries: Map<string, TitleSummary>
  @Local keep: string = ''

  aboutToAppear(): void { this.keep = this.fix.suggested }

  private choices(): string[] {
    const names = this.fix.titles
    return names.includes(this.fix.suggested) ? names : names.concat([this.fix.suggested])
  }

  private renameMenu(): MenuElement[] {
    const options: MenuElement[] = []
    for (const title of this.fix.titles) {
      options.push({ value: '把「' + title + '」改成…', action: (): void => this.journal.editTitle([title], title) })
    }
    return options
  }

  @Computed
  get film(): Film | undefined {
    return this.journal.byId.get(this.summaries.get(this.fix.titles[0])?.id ?? '')
  }

  build() {
    Column({ space: 12 }) {
      Row({ space: 13 }) {
        if (this.film) { Poster({ film: this.film, posterWidth: 58, corner: 7, pixels: 154 }) }
        Column() {
          Text(this.fix.reason === 'typo' ? '疑似错别字（读音相同）' : '同一部片有几种写法')
            .fontSize(13).fontWeight(FontWeight.Bold).fontColor(accent)
          ForEach(this.choices(), (title: string) => {
            Row({ space: 9 }) {
              Stack() {
                if (this.keep === title) { Row().width(10).height(10).borderRadius(5).backgroundColor(accent) }
              }.width(19).height(19).border({ width: 1.6, color: this.keep === title ? accent : muted }).borderRadius(10)
              Column({ space: 2 }) {
                Text(title).fontSize(15).fontColor(ink).fontWeight(this.keep === title ? FontWeight.Bold : FontWeight.Normal)
                Text(this.summaries.has(title) ? (this.summaries.get(title)?.count ?? 0) + ' 场' : 'TMDB 上的片名')
                  .fontSize(12).fontColor(muted)
              }.layoutWeight(1).alignItems(HorizontalAlign.Start).padding({ top: 5, bottom: 5 })
            }.width('100%').constraintSize({ minHeight: 45 }).id('keep-' + title).accessibilitySelected(this.keep === title)
            .onClick((): void => { this.keep = title })
          }, (title: string): string => title)
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      }.width('100%').alignItems(VerticalAlign.Top)
      Row({ space: 7 }) {
        Button('统一为所选').fontColor(onAccent).backgroundColor(accent).fontSize(15).height(48)
          .layoutWeight(1).enabled(this.fix.titles.length !== 1 || this.fix.titles[0] !== this.keep).id('unify')
          .onClick((): void => this.journal.editTitle(this.fix.titles, this.keep))
        Button('忽略').fontSize(14).fontColor(accent).backgroundColor(Color.Transparent).id('ignoreFix')
          .onClick((): void => this.journal.ignoreTitle(this.fix.id))
        Image($r('app.media.more')).colorFilter(iconColor(this.getUIContext(), ink)).width(40).height(40)
          .objectFit(ImageFit.Contain).padding(10).bindMenu(this.renameMenu()).accessibilityText('更多')
      }.width('100%')
    }.titleCard()
  }
}

@ComponentV2
struct ReviewCard {
  @Require @Param journal: Journal
  @Require @Param review: TitleReview
  @Require @Param visits: number
  @Param film: Film | undefined = undefined

  build() {
    Column({ space: 12 }) {
      Row({ space: 14 }) {
        if (this.film) { Poster({ film: this.film, posterWidth: 66, corner: 7, pixels: 154 }) }
        Column({ space: 7 }) {
          Text('你的片名 · ' + this.visits + ' 场').fontColor(muted).fontSize(11)
          Text(this.review.title).fontWeight(FontWeight.Bold).fontSize(17).fontColor(ink)
          Text('匹配到《' + this.review.match.title + '》' + (this.review.match.year ? ' · ' + this.review.match.year + ' 年' : ''))
            .fontSize(14).fontColor(muted)
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      }.width('100%')
      Flex({ wrap: FlexWrap.Wrap }) {
        Button('换海报').fontColor(onAccent).backgroundColor(accent).fontSize(14).height(40)
          .onClick((): void => this.journal.pickPoster(this.review.title))
        Button('采用片名').fontColor(accent).backgroundColor(Color.Transparent).fontSize(14).height(40)
          .onClick((): void => this.journal.editTitle([this.review.title], this.review.match.title))
        Button('忽略').fontSize(14).fontColor(accent).backgroundColor(Color.Transparent).height(40)
          .id('ignoreReview').onClick((): void => this.journal.ignoreTitle(this.review.id))
      }.width('100%')
    }.titleCard()
  }
}

@ComponentV2
export struct Titles {
  @Require @Param journal: Journal
  @Local term: string = ''
  @Local report?: TitleDesk
  private request: number = 0
  private timer: number = -1
  @Local private routeM: RouteMotion = new RouteMotion()

  @Computed
  get ignored(): Set<string> {
    const settings = this.journal.settings
    return new Set<string>((settings.ignoredTitleFixes ?? []).concat(settings.ignoredMatchReviews ?? []))
  }

  @Computed
  get summaries(): Map<string, TitleSummary> {
    const map = new Map<string, TitleSummary>()
    this.report?.titles.forEach((item: TitleSummary): void => { map.set(item.title, item) })
    return map
  }

  @Computed
  get fixes(): TitleFix[] {
    return this.report?.fixes.filter((fix: TitleFix): boolean => !this.ignored.has(fix.id)) ?? []
  }

  @Computed
  get reviews(): TitleReview[] {
    return this.report?.reviews.filter((review: TitleReview): boolean => !this.ignored.has(review.id)) ?? []
  }

  aboutToAppear(): void { this.load() }

  aboutToDisappear(): void {
    clearTimeout(this.timer)
    this.request++
  }

  @Monitor('journal.library')
  load(): void {
    const serial = ++this.request
    clearTimeout(this.timer)
    this.timer = setTimeout((): void => {
      this.journal.titles(this.term).then((result: TitleDesk): void => {
        if (serial === this.request) { this.report = result }
      }).catch((e: Error): void => { this.journal.problem = e.message })
    }, this.term ? 90 : 0)
  }

  @Builder
  searchList() {
    Repeat<TitleSummary>(this.report?.titles ?? []).each((entry: RepeatItem<TitleSummary>) => {
      ListItem() {
        Row({ space: 13 }) {
          if (this.journal.byId.has(entry.item.id)) {
            Poster({ film: this.journal.byId.get(entry.item.id)!, posterWidth: 38, corner: 6, pixels: 154 })
          }
          Column({ space: 5 }) {
            Text(entry.item.title).fontSize(15).fontWeight(FontWeight.Medium).fontColor(ink)
            Text(entry.item.count + ' 场').fontSize(13).fontColor(muted)
          }.alignItems(HorizontalAlign.Start).layoutWeight(1)
          Button('换海报').fontColor(accent).backgroundColor(Color.Transparent).fontSize(14)
            .onClick((): void => this.journal.pickPoster(entry.item.title))
          Image($r('sys.media.ohos_ic_public_edit')).width(18).height(18).colorFilter(iconColor(this.getUIContext(), muted))
        }.titleCard().id('title-' + entry.item.title)
        .onClick((): void => {
          this.getUIContext().getFocusController().clearFocus()
          this.journal.editTitle([entry.item.title], entry.item.title)
        })
      }
    }).key((entry: TitleSummary): string => entry.title).virtualScroll()
  }

  @Builder
  reportHeading(heading: string, hint: string) {
    Column({ space: 4 }) {
      Text(heading).fontColor(ink).fontSize(20).fontWeight(FontWeight.Bold)
      Text(hint).fontColor(muted).fontSize(13).lineHeight(18)
    }.alignItems(HorizontalAlign.Start).width('100%').padding({ top: 6 })
  }

  @Builder
  groups() {
    if (this.fixes.length > 0) {
      ListItem() { this.reportHeading('建议改正', '同一部片统一成一种写法，海报跟着走。') }
      Repeat<TitleFix>(this.fixes).each((group: RepeatItem<TitleFix>) => {
        ListItem() {
          FixGroup({ journal: this.journal, fix: group.item, summaries: this.summaries })
        }
      }).key((fix: TitleFix): string => fix.id).virtualScroll()
    }
    if (this.reviews.length > 0) {
      ListItem() { this.reportHeading('核对海报', '这些片名和匹配到的影片差别较大，可能是译名不同，也可能配错了海报。') }
      Repeat<TitleReview>(this.reviews).each((review: RepeatItem<TitleReview>) => {
        ListItem() {
          ReviewCard({ journal: this.journal, review: review.item, visits: this.summaries.get(review.item.title)?.count ?? 1,
            film: this.journal.byId.get(this.summaries.get(review.item.title)?.id ?? '') })
        }
      }).key((review: TitleReview): string => review.id).virtualScroll()
    }
    if (!this.fixes.length && !this.reviews.length) {
      ListItem() {
        EmptyState({ headline: '没发现问题', detail: '可搜索片名手动修改' })
      }
    }
    if (this.ignored.size > 0) {
      ListItem() {
        Button('恢复已忽略的 ' + this.ignored.size + ' 条').fontColor(accent).fontSize(14)
          .backgroundColor(Color.Transparent).id('restoreIgnored').onClick((): void => this.journal.ignoreTitle())
      }
    }
  }

  build() {
    NavDestination() {
      Column() {
        ToolHeader({ journal: this.journal, caption: '片名纠错' })
        QueryField({ keyName: 'titleQuery', currentText: this.term, prompt: '搜索片名，手动改名',
          update: (text: string): void => { this.term = text; this.report = undefined; this.load() } })
          .constraintSize({ maxWidth: 760 })
        List({ space: 13 }) {
          if (!this.report) {
            ListItem() { LoadingProgress().width(32).height(32).color(accent) }
          } else if (this.term.trim()) {
            if (this.report.titles.length) { this.searchList() }
            else { ListItem() { Text('没有片名包含「' + this.term + '」').fontColor(muted).fontSize(14) } }
          } else {
            this.groups()
          }
        }.layoutWeight(1).width('100%').constraintSize({ maxWidth: 760 }).padding({ left: 17, right: 17 })
        .contentStartOffset(17).contentEndOffset(this.journal.insets.bottom + 60).id('titleList').scrollBar(BarState.Off)
        .onScrollStart((): void => this.getUIContext().getFocusController().clearFocus())
      }.width('100%').height('100%').padding(this.journal.insets.topAndSides).backgroundColor(paper)
    }.hideTitleBar(true).onBackPressed((): boolean => false)
    .onReady((ctx: NavDestinationContext): void => {
      this.routeM = motionFor(ctx.navDestinationId ?? '')
    })
    .translate({ x: this.routeM.dx, y: this.routeM.dy })
    .brightness(1 - 0.16 * this.routeM.dim)
    .shadow(this.routeM.shadow > 0.001
      ? { radius: 26 * this.routeM.shadow, offsetX: -10 * this.routeM.shadow, color: '#47000000' }
      : { radius: 0, color: Color.Transparent })
  }
}

@ComponentV2
export struct TitleRename {
  @Require @Param journal: Journal
  @Local target: string = ''
  @Local change?: TitleChange
  private generation: number = 0
  @Local private routeM: RouteMotion = new RouteMotion()

  aboutToAppear(): void { this.preview(this.journal.titleTarget) }

  @Computed
  get suggested(): string[] {
    const names = new Set<string>()
    for (const film of this.journal.library.items) {
      if (film.poster && this.journal.titleNames.includes(film.record.title)) { names.add(film.poster.title) }
    }
    return Array.from(names)
  }

  @Monitor('journal.library')
  refresh(): void { this.preview(this.target) }

  private preview(text: string): void {
    this.target = text
    const generation = ++this.generation
    this.change = undefined
    if (!text.trim()) { return }
    this.journal.previewTitle(this.journal.titleNames, text).then((change: TitleChange): void => {
      if (this.generation === generation) { this.change = change }
    }).catch((e: Error): void => { this.journal.problem = e.message })
  }

  build() {
    NavDestination() {
      Column() {
        ToolHeader({ journal: this.journal, caption: this.journal.titleNames.length > 1 ? '统一片名' : '改片名' })
        Scroll() {
          Column({ space: 14 }) {
            Text('《' + this.journal.titleNames.join('》、《') + '》').fontSize(15).fontColor(muted)
              .width('100%').padding({ left: 20, right: 20 })
            QueryField({ keyName: 'newTitle', currentText: this.target, prompt: '输入片名', editing: true,
              update: (text: string): void => this.preview(text) })
            ForEach(this.suggested, (name: string) => {
              if (name !== this.target) {
                Button('采用 TMDB 片名「' + name + '」').fontColor(accent).backgroundColor(Color.Transparent)
                  .fontSize(14).onClick((): void => this.preview(name))
              }
            }, (name: string): string => name)
            if (this.change && this.change.affected > 0) {
              Column({ space: 9 }) {
                Text('将改动 ' + this.change.affected + ' 场，目标片名已有 ' + this.change.existing + ' 场，合并后共 ' +
                  this.change.total + ' 场。').id('titlePreview').fontSize(15).fontColor(ink).lineHeight(23)
                Text('保留全部场次。目标片名没有海报时带入原海报，改名会随片库同步。').fontSize(13).fontColor(muted).lineHeight(20)
              }.width('100%').padding({ left: 20, right: 20 }).alignItems(HorizontalAlign.Start)
            }
            Button('确认改名').backgroundColor(accent).fontColor(onAccent).width('calc(100% - 40vp)').height(46)
              .id('confirmRename').enabled(!!this.change?.affected && !this.journal.busy)
              .onClick((): void => {
                if (this.change?.affected) { this.journal.rename(this.journal.titleNames, this.change.target) }
              })
          }.width('100%').constraintSize({ maxWidth: 650 }).padding({ top: 22, bottom: this.journal.insets.bottom + 54 })
        }.width('100%').layoutWeight(1).align(Alignment.Top)
      }.backgroundColor(paper).width('100%').height('100%').padding(this.journal.insets.topAndSides)
    }.hideTitleBar(true).onBackPressed((): boolean => false)
    .onReady((ctx: NavDestinationContext): void => {
      this.routeM = motionFor(ctx.navDestinationId ?? '')
    })
    .translate({ x: this.routeM.dx, y: this.routeM.dy })
    .brightness(1 - 0.16 * this.routeM.dim)
    .shadow(this.routeM.shadow > 0.001
      ? { radius: 26 * this.routeM.shadow, offsetX: -10 * this.routeM.shadow, color: '#47000000' }
      : { radius: 0, color: Color.Transparent })
  }
}
