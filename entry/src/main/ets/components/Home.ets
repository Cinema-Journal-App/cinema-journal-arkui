import { LengthMetrics } from '@kit.ArkUI'
import { common } from '@kit.AbilityKit'
import { Journal } from '../model/Journal'
import { FeedRow, HomeFeed, MonthMark, TileLayout } from '../model/HomeFeed'
import { Film, spokenSummary } from '../model/Library'
import { EmptyLibrary, Masthead, Toolbar, YearHeading } from './Masthead'
import { PosterTile } from './Poster'
import { Hero } from './Hero'
import { TicketCard } from './Ticket'
import { accent, amber, confirmDelete, floatingTitle, ink, onAccent, paper, paperTint, RoundAction } from './Design'

@ComponentV2
export struct Home {
  @Require @Param journal: Journal
  @Require @BuilderParam destination: (name: string) => void
  @Local span: number = 0
  @Local fontScale: number = 1
  @Local scrolled: boolean = false
  @Local showTimeline: boolean = false
  @Local dragLabel: string = ''
  @Local thumb: number = 0
  @Local currentYear: number = 0
  @Local rail: number = 0
  private scroller: Scroller = new Scroller()
  private first: number = 0
  private last: number = 0
  private anchorId: string = ''
  private hideTimer: number = -1

  @Computed
  get headerHeight(): number { return this.journal.insets.top + 58 }

  @Computed
  get feed(): HomeFeed {
    return new HomeFeed(this.journal.library, this.span, this.journal.tickets, this.fontScale)
  }

  aboutToDisappear(): void {
    clearTimeout(this.hideTimer)
  }

  @Monitor('journal.anchor', 'journal.tickets', 'span', 'fontScale')
  reposition(): void {
    const requested = this.journal.anchor
    const id = requested || this.anchorId
    const row = this.feed.index.get(id)
    if (row !== undefined && (!requested || row < this.first || row > this.last)) {
      this.jumpToRow(row)
    }
    if (requested) { this.journal.anchor = '' }
  }

  private jumpToRow(row: number): void {
    this.scroller.scrollToIndex(row, false, ScrollAlign.START,
      { extraOffset: LengthMetrics.vp(row === 0 ? 0 : -this.headerHeight) })
  }

  private visibleRows(first: number, last: number): void {
    this.first = first
    this.last = last
    this.scrolled = first > 0
    if (first > 0) {
      this.anchorId = this.feed.rows[first - 1]?.ids[0] ?? this.feed.rows[first]?.ids[0] ?? ''
    } else {
      this.anchorId = ''
    }
    if (!this.dragLabel) {
      const bottom = last === this.feed.rows.length
      this.thumb = bottom ? 1 : first / Math.max(1, this.feed.rows.length)
      this.currentYear = this.feed.rows[bottom ? last - 1 : Math.max(0, first - 1)]?.section.year ?? 0
    }
  }

  private showRail(): void {
    clearTimeout(this.hideTimer)
    this.showTimeline = true
  }

  private fadeRail(): void {
    clearTimeout(this.hideTimer)
    this.hideTimer = setTimeout((): void => { this.showTimeline = false }, 1800)
  }

  private seek(event: TouchEvent): void {
    if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      this.dragLabel = ''
      this.visibleRows(this.first, this.last)
      this.fadeRail()
      return
    }
    if (!event.touches.length || this.rail < 1) { return }
    this.showRail()
    this.thumb = Math.min(1, Math.max(0, (event.touches[0].y - 18) / (this.rail - 36)))
    const mark: MonthMark = this.feed.nearest(this.thumb)
    const label = mark.year + ' 年 ' + mark.month + ' 月'
    if (label !== this.dragLabel) {
      this.dragLabel = label
      this.currentYear = mark.year
      this.jumpToRow(mark.target)
    }
  }

  private actions(film: Film): void {
    this.getUIContext().showActionSheet({
      title: film.record.title,
      message: film.fullDate,
      sheets: [
        { title: '从这场开始放映 ' + film.viewingYear + ' 年', action: (): void =>
          this.journal.play(film.viewingYear, film.record.id) },
        { title: '编辑', action: (): void => this.journal.edit(film) },
        { title: '删除', action: (): void => confirmDelete(this.getUIContext(), this.journal, film) }
      ],
      confirm: { value: '取消', action: (): void => {} }
    })
  }

  private quickEntry(): void {
    this.getUIContext().showActionSheet({
      title: '新增记录', message: '选择录入方式',
      sheets: [
        { title: '从相册识票', action: (): void => this.journal.edit(undefined, 'album') },
        { title: '扫描纸质票', action: (): void => this.journal.edit(undefined, 'camera') },
        { title: '手动录入', action: (): void => this.journal.edit() }
      ],
      confirm: { value: '取消', action: (): void => {} }
    })
  }

  @Builder
  timeline() {
    Stack({ alignContent: Alignment.TopEnd }) {
      if (this.dragLabel) {
        Text(this.dragLabel).fontSize(14).fontWeight(FontWeight.Medium).fontColor('#21190D').maxLines(1)
          .backgroundColor(amber).padding({ left: 14, right: 14 }).borderRadius(18).height(36)
          .margin({ right: 56 }).offset({ y: Math.max(0, (this.rail - 36) * this.thumb) })
          .hitTestBehavior(HitTestMode.None)
      }
      Stack({ alignContent: Alignment.TopEnd }) {
        Text(this.dragLabel ? '≡' : this.currentYear.toString()).textAlign(TextAlign.Center)
          .fontSize(this.dragLabel ? 18 : 12).fontWeight(FontWeight.Bold).maxLines(1)
          .fontColor(this.dragLabel ? '#21190D' : paper).height(36).width(this.dragLabel ? 36 : 54)
          .borderRadius(18).backgroundColor(this.dragLabel ? amber : ink).margin({ right: 5 })
          .offset({ y: Math.max(0, (this.rail - 36) * this.thumb) })
      }.width(60).height('100%').onTouch((e: TouchEvent): void => { this.seek(e) })
    }.width(196).height('calc(100% - ' + (this.headerHeight + this.journal.insets.bottom + 112) + 'vp)')
    .position({ right: 0, top: this.headerHeight + 12 }).hitTestBehavior(HitTestMode.Transparent)
    .onAreaChange((oldArea: Area, area: Area): void => { this.rail = Number(area.height) })
  }

  @Builder
  browse() {
    List({ scroller: this.scroller }) {
      ListItem() {
        Column() {
          Masthead({ journal: this.journal, wide: this.span >= 600 * this.feed.scale })
          if (this.journal.library.featured.length > 0) {
            Column() {
              Hero({ journal: this.journal, wide: this.feed.wide, typeScale: this.feed.scale,
                compact: this.span - 32 < 332 * this.feed.scale })
            }.width('100%').padding({ left: 16, right: 16 })
          }
        }.width('100%').padding({ top: this.headerHeight })
      }
      Repeat<FeedRow>(this.feed.rows)
        .each((row: RepeatItem<FeedRow>) => {
          ListItem() {
            if (row.item.ids.length === 0) {
              YearHeading({ journal: this.journal, section: row.item.section, wide: this.feed.wide,
                marks: this.feed.marks, jump: (index: number): void => {
                  this.jumpToRow(index)
                } })
            } else {
              Row({ space: this.feed.gap }) {
                Repeat<string>(row.item.ids).each((cell: RepeatItem<string>) => {
                  LibraryTile({ journal: this.journal, recordId: cell.item, grid: this.feed })
                    .id('film-' + cell.item).onClick((): void => {
                      const film = this.journal.byId.get(cell.item)
                      if (film) { this.journal.open(film) }
                    }).gesture(LongPressGesture({ duration: 500, repeat: false }).onAction((): void => {
                      const film = this.journal.byId.get(cell.item)
                      if (film) { this.actions(film) }
                    }))
                }).key((id: string): string => id)
              }.width('100%').alignItems(VerticalAlign.Top)
              .padding({ left: 16, right: 16, top: row.item.first ? 0 : this.journal.tickets ? 18 : 22 })
            }
          }
        }).key((row: FeedRow): string => row.key).virtualScroll()
    }.height('100%').width('100%').cachedCount(3).scrollBar(BarState.Off)
    .contentEndOffset(this.journal.insets.bottom + 112)
    .edgeEffect(EdgeEffect.Spring).id('feed')
    .onScrollIndex((first: number, last: number): void => this.visibleRows(first, last))
    .onScrollStart((): void => this.showRail()).onScrollStop((): void => this.fadeRail())
  }

  @Builder
  header() {
    Column() {
      Toolbar({ journal: this.journal, showTitle: this.scrolled,
        showWordmark: this.span >= 292 + 112 * this.fontScale, jump: (year: number): void => {
          this.jumpToRow(this.feed.headers.get(year) ?? 0)
        } })
    }.width('100%').padding(this.journal.insets.topAndSides)
  }

  @Builder
  shelf() {
    Stack() {
      if (this.span > 0 && this.journal.library.items.length > 0) {
        Refresh({ refreshing: this.journal.syncing }) {
          this.browse()
        }.width('100%').height('100%').pullToRefresh(!!this.journal.keys.sync)
        .onRefreshing((): void => {
          if (!this.journal.syncing && this.journal.keys.sync) { this.journal.syncNow() }
        })
      } else if (!this.journal.library.items.length) {
        Scroll() { EmptyLibrary({ journal: this.journal }) }.height('100%').width('100%')
          .padding({ top: this.headerHeight, bottom: this.journal.insets.bottom })
      }
      Row().height(this.headerHeight + 8).width('100%').position({ top: 0 })
        .linearGradient({ angle: 180, colors: [
          [paperTint(this.getUIContext(), 'FF'), 0], [paperTint(this.getUIContext(), 'F0'), .55],
          [paperTint(this.getUIContext(), 'BB'), .80], [paperTint(this.getUIContext(), '00'), 1]
        ] }).hitTestBehavior(HitTestMode.None)
      if (this.journal.library.items.length > 0) {
        if (this.showTimeline && this.feed.rows.length > 12 && this.feed.marks.length > 0) {
          this.timeline()
        }
        RoundAction({ symbolImage: $r('sys.media.ohos_ic_public_add'), circleColor: accent,
          labelText: '新增记录', diameter: 56, glyphSize: 29, tint: onAccent, act: (): void => this.journal.edit() })
          .position({ right: 20, bottom: this.journal.insets.bottom + 16 })
          .shadow({ radius: 12, offsetY: 6, color: '#40000000' }).id('add')
          .priorityGesture(LongPressGesture({ duration: 500, repeat: false }).onAction((): void => this.quickEntry()))
      }
      if (this.journal.undoable) { UndoBar({ journal: this.journal, span: this.span }) }
    }.width('100%').height('100%').backgroundColor(paper)
    .onAreaChange((oldArea: Area, area: Area): void => {
      this.span = Number(area.width)
      this.fontScale = (this.getUIContext().getHostContext() as common.UIAbilityContext).config.fontSizeScale ?? 1
    })
  }

  build() {
    Navigation(this.journal.routes) {
      Column() { this.shelf() }.width('100%').height('100%').padding(this.journal.insets.sides)
    }.mode(NavigationMode.Stack).navDestination(this.destination).hideToolBar(true)
    .title({ builder: this.header, height: this.headerHeight }, floatingTitle).titleMode(NavigationTitleMode.Mini).hideBackButton(true)
    .width('100%').height('100%').backgroundColor(paper)
  }
}

@ComponentV2
export struct UndoBar {
  @Require @Param journal: Journal
  @Require @Param span: number

  build() {
    Row() {
      Text('已删除《' + this.journal.undoable?.record.title + '》').fontColor(paper)
        .fontSize(14).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
      Button('撤销').fontColor(amber).fontSize(15).backgroundColor(Color.Transparent).id('undo')
        .onClick((): void => this.journal.undo())
      Image($r('sys.media.ohos_ic_public_close')).fillColor(paper).width(40).height(40).padding(11)
        .accessibilityText('关闭').id('dismissUndo').onClick((): void => this.journal.dismissUndo())
    }.padding({ left: 18, right: 5, top: 6, bottom: 6 }).backgroundColor(ink)
    .width(Math.min(560, this.span - 32)).borderRadius(18).position({ bottom: this.journal.insets.bottom + 16, left: Math.max(16, (this.span - 560) / 2) })
  }
}

// 虚拟列表以场次 ID 复用卡片，换图和编辑后从当前片库取票面。
@ComponentV2
export struct LibraryTile {
  @Require @Param journal: Journal
  @Require @Param recordId: string
  @Require @Param grid: TileLayout
  @Param scene: string = 'wall-'

  @Computed
  get marker(): string { return this.scene + this.recordId }

  @Computed
  get film(): Film | undefined { return this.journal.byId.get(this.recordId) }

  build() {
    Column() {
      if (this.film) {
        if (this.journal.tickets) {
          TicketCard({ film: this.film, marker: this.marker, lifted: this.journal.lifting === this.marker,
            torn: this.journal.tearing === this.marker, tileWidth: this.grid.tile, tall: this.grid.ticketHeight,
            coverWidth: this.grid.coverWidth, tabWidth: this.grid.tabWidth,
            splitPrice: this.grid.splitPrice, showAdmit: this.grid.showAdmit })
        } else {
          PosterTile({ film: this.film, tileWidth: this.grid.tile, marker: this.marker,
            reduced: this.journal.reduced || this.journal.reading || !this.journal.foreground || this.journal.pages.length > 0,
            lifted: this.journal.lifting === this.marker })
        }
      }
    }.width(this.grid.tile)
    .accessibilityGroup(true).accessibilityText(this.film ? spokenSummary(this.film) : '')
  }
}
