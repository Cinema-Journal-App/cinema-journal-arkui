import { LengthMetrics } from '@kit.ArkUI'
import { common } from '@kit.AbilityKit'
import { Journal } from '../model/Journal'
import { FeedRow, GridAnchor, HomeFeed, MonthMark, TileLayout } from '../model/HomeFeed'
import { Film, spokenSummary } from '../model/Library'
import { PickupReady, upcomingPickupFilms } from '../model/PickupCodes'
import { EmptyLibrary, HomeShade, Masthead, Toolbar, YearHeading } from './Masthead'
import { PickupViewer, HomePickupBanner } from './PickupCode'
import { PosterTile } from './Poster'
import { Hero } from './Hero'
import { TicketCard } from './Ticket'
import { canMinimalReveal, minimalRevealScroll } from './TicketMotion'
import { accent, amber, confirmDelete, FloatingMaterial, floatingTitle, ink, isDark, onAccent, paper, PageFocus } from './Design'

@ComponentV2
export struct Home {
  @Require @Param journal: Journal
  @Require @BuilderParam destination: (name: string) => void
  @Local span: number = 0
  @Local fontScale: number = 1
  @Local showTimeline: boolean = false
  @Local dragLabel: string = ''
  @Local thumb: number = 0
  @Local currentYear: number = 0
  @Local private addPress: boolean = false
  @Local private pickups: PickupReady[] = []
  @Local private pickupOpen: boolean = false
  @Local private pickupFilmId: string = ''
  private pickupJob: number = 0
  private dragStartThumb: number = 0
  private scroller: Scroller = new Scroller()
  private first: number = 0
  private last: number = 0
  private anchor: GridAnchor = new GridAnchor(this.scroller)
  private hideTimer: number = -1

  @Computed
  get headerHeight(): number { return this.journal.insets.top + 60 }

  @Computed
  get thumbTravel(): number {
    return Math.max(1, this.journal.navHeightVp - this.headerHeight - this.journal.insets.bottom - 112 - 36)
  }

  @Computed
  get feed(): HomeFeed {
    return new HomeFeed(this.journal.library, this.span, this.journal.tickets, this.fontScale, this.journal.posterColumns)
  }

  aboutToAppear(): void {
    this.journal.registerReveal('home', this.revealSource)
    this.refreshPickups()
  }

  aboutToDisappear(): void {
    this.pickupJob++
    this.journal.setOverlay('pickup-home', false)
    clearTimeout(this.hideTimer)
    this.anchor.save('')
    this.journal.unregisterReveal('home', this.revealSource)
  }

  @Monitor('journal.library', 'journal.photoRevision')
  refreshPickups(): void {
    const job = ++this.pickupJob
    const host = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined
    if (!host) { return }
    const films = this.journal.library.items
    if (!films.some((film: Film): boolean => film.upcoming)) {
      this.pickups = []
      this.closePickup()
      return
    }
    upcomingPickupFilms(films, host.filesDir).then((ready: PickupReady[]): void => {
      if (job !== this.pickupJob) { return }
      this.pickups = ready
      if (this.pickupOpen) {
        if (ready.length === 0) {
          this.closePickup()
        } else if (!ready.some((item: PickupReady): boolean => item.film.record.id === this.pickupFilmId)) {
          this.pickupFilmId = ready[0].film.record.id
        }
      }
    }).catch((): void => {})
  }

  private openPickup(id: string): void {
    this.pickupFilmId = id
    this.pickupOpen = true
    this.journal.setOverlay('pickup-home', true)
  }

  private closePickup(): void {
    this.pickupOpen = false
    this.journal.setOverlay('pickup-home', false)
  }

  @Builder
  pickupCover() {
    if (this.pickups.length > 0) {
      PickupViewer({
        pickups: this.pickups,
        initialId: this.pickupFilmId,
        revision: this.journal.photoRevision,
        reduced: this.journal.motionReduced,
        insets: this.journal.insets,
        allowDetail: true,
        onOpenDetail: (id: string): void => {
          const film = this.journal.byId.get(id)
          if (film) { this.journal.open(film) }
        },
        onDismiss: (): void => this.closePickup()
      })
    }
  }

  private revealSource = (id: string): boolean => {
    const row = this.feed.index.get(id)
    if (row === undefined) { return false }
    const ui = this.getUIContext()
    const box = ui.getFrameNodeById('feed')
    if (!box || !box.isAttached()) { return false }
    const node = ui.getFrameNodeById('wall-' + id)
    if (node && node.isAttached()) {
      if (!canMinimalReveal(ui, 'wall-' + id, 'feed', this.headerHeight, 32)) { return false }
      if (!minimalRevealScroll(ui, this.scroller, 'wall-' + id, 'feed', this.headerHeight, '', 32)) { return false }
      this.anchor.save(id, this.headerHeight)
      return true
    }
    // List 与 HomeFeed 的行号均包含第 0 行推荐卡。只在详情盖住底页时露出紧邻的虚拟行。
    if (row !== this.first - 1 && row !== this.last + 1) { return false }
    if (row < this.first) {
      this.jumpToRow(row)
    } else {
      this.scroller.scrollToIndex(row, false, ScrollAlign.END)
    }
    this.anchor.save(id, this.headerHeight)
    return true
  }

  @Monitor('journal.anchor')
  revealRecord(): void {
    const requested = this.journal.anchor
    if (requested) {
      const row = this.feed.index.get(requested)
      this.journal.anchor = ''
      if (row !== undefined && (row < this.first || row > this.last)) {
        this.jumpToRow(row)
      }
    }
  }

  @Monitor('journal.tickets', 'journal.posterColumns', 'span', 'fontScale')
  reposition(): void {
    this.journal.keepDetailVisible(this.anchor, 'wall-', this.headerHeight)
    this.anchor.restore(this.getUIContext(), this.feed.index.get(this.anchor.id) ?? -1, this.feed, this.headerHeight)
  }

  private jumpToRow(row: number): void {
    const id = row === 0 ? '' : this.feed.rows[row - 1]?.ids[0] ?? this.feed.rows[row]?.ids[0] ?? ''
    this.anchor.save(id, this.headerHeight)
    this.scroller.scrollToIndex(row, false, ScrollAlign.START,
      { extraOffset: LengthMetrics.vp(row === 0 ? 0 : -this.headerHeight) })
  }

  private updateTitle(): void {
    this.journal.homeTitleVisible = this.first > 0 && this.span >= 292 + 112 * this.fontScale
  }

  private visibleRows(first: number, last: number): void {
    this.first = first
    this.last = last
    this.updateTitle()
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
    if (this.dragLabel) { return }
    const row = this.first && !this.feed.rows[this.first - 1]?.ids.length ? this.first + 1 : this.first
    this.anchor.settle(this.feed.rows[row - 1]?.ids[0] ?? '', row)
    clearTimeout(this.hideTimer)
    this.hideTimer = setTimeout((): void => { this.showTimeline = false }, 1800)
  }

  private seek(offsetY: number): void {
    this.thumb = Math.min(1, Math.max(0, this.dragStartThumb + offsetY / this.thumbTravel))
    const mark: MonthMark = this.feed.nearest(this.thumb)
    const label = mark.year + ' 年 ' + mark.month + ' 月'
    if (label !== this.dragLabel) {
      this.dragLabel = label
      this.currentYear = mark.year
      this.jumpToRow(mark.target)
    }
  }

  private finishSeek(): void {
    this.dragLabel = ''
    this.visibleRows(this.first, this.last)
    this.fadeRail()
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
      confirm: { value: '取消', action: (): void => {} },
      onWillAppear: (): void => { this.journal.setOverlay('sheet', true) },
      onDidDisappear: (): void => { this.journal.setOverlay('sheet', false) }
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
      confirm: { value: '取消', action: (): void => {} },
      onWillAppear: (): void => { this.journal.setOverlay('sheet', true) },
      onDidDisappear: (): void => { this.journal.setOverlay('sheet', false) }
    })
  }

  @Builder
  timeline() {
    Row({ space: 15 }) {
      if (this.dragLabel) {
        Text(this.dragLabel).fontSize(14).fontWeight(FontWeight.Medium).fontColor(ink).maxLines(1)
          .attributeModifier(new FloatingMaterial()).padding({ left: 14, right: 14 })
          .borderRadius(18).height(36)
          .hitTestBehavior(HitTestMode.None)
      }
      Text(this.dragLabel ? '≡' : this.currentYear.toString()).textAlign(TextAlign.Center)
        .fontSize(this.dragLabel ? 18 : 12).fontWeight(FontWeight.Bold).maxLines(1)
        .fontColor(ink).height(36).width(this.dragLabel ? 36 : 54)
        .borderRadius(18).attributeModifier(new FloatingMaterial()).id('timeline')
        .gesture(PanGesture({ direction: PanDirection.Vertical, distance: 5 })
          .onActionStart((e: GestureEvent): void => {
            this.showRail()
            this.dragStartThumb = this.thumb
            this.seek(e.offsetY)
          })
          .onActionUpdate((e: GestureEvent): void => this.seek(e.offsetY))
          .onActionEnd((): void => this.finishSeek())
          .onActionCancel((): void => this.finishSeek()))
    }.position({ right: 5, top: this.headerHeight + 12 + this.thumbTravel * this.thumb })
    .transition(TransitionEffect.OPACITY.animation({ duration: this.journal.motionReduced ? 0 : 160, curve: Curve.EaseOut }))
  }

  @Builder
  browse() {
    List({ scroller: this.scroller }) {
      ListItem() {
        Column() {
          Masthead({ journal: this.journal, wide: this.span >= 600 * this.feed.scale })
          if (this.pickups.length > 0) {
            HomePickupBanner({
              pickups: this.pickups,
              wide: this.feed.wide,
              narrow: this.span < 320,
              onOpenPickup: (ready: PickupReady): void => this.openPickup(ready.film.record.id)
            })
          }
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
              .padding({ left: this.feed.margin, right: this.feed.margin, top: row.item.first ? 0 : this.journal.tickets ? 18 : 22 })
            }
          }
        }).key((row: FeedRow): string => row.key).virtualScroll()
    }.height('100%').width('100%').cachedCount(3).scrollBar(BarState.Off)
    .contentEndOffset(this.journal.insets.bottom + 112)
    .edgeEffect(EdgeEffect.Spring).id('feed')
    .onScrollIndex((first: number, last: number): void => this.visibleRows(first, last))
    .onDidScroll((_dy: number, state: ScrollState): void => this.anchor.track(state))
    .onScrollStart((): void => this.showRail()).onScrollStop((): void => this.fadeRail())
  }

  @Builder
  header() {
    Column() {
      Toolbar({ journal: this.journal, grid: this.feed, jump: (year: number): void => {
        this.jumpToRow(this.feed.headers.get(year) ?? 0)
      } }).opacity(this.journal.detailBarVisible ? 0 : 1)
    }.width('100%').padding(this.journal.insets.topAndSides)
    .attributeModifier(new PageFocus(this.journal.openForms > 0))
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
      HomeShade({ journal: this.journal }).position({ top: 0 }).opacity(this.journal.detailBarVisible ? 0 : 1)
        .hitTestBehavior(HitTestMode.None)
      if (this.journal.library.items.length > 0) {
        if (this.showTimeline && this.feed.rows.length > 12 && this.feed.marks.length > 0) {
          this.timeline()
        }
        Stack() {
          Image($r('sys.media.ohos_ic_public_add')).width(28).height(28).objectFit(ImageFit.Contain)
            .fillColor(isDark(this.getUIContext()) ? Color.White : '#231709')
        }.width(56).height(56).borderRadius(28)
        .linearGradient({ angle: 145, colors: isDark(this.getUIContext())
          ? [['#FBBF24', 0], ['#D97706', 1]] : [['#F59E0B', 0], ['#C2560B', 1]] })
        .border({ width: 1, color: '#40FFFFFF' })
        .shadow({ radius: 18, offsetY: 6, color: isDark(this.getUIContext()) ? '#59D97706' : '#59C8610B' })
        .scale({ x: this.addPress ? 0.91 : 1, y: this.addPress ? 0.91 : 1 })
        .animation({ duration: 180, curve: Curve.EaseOut })
        // 右边距对齐物理像素，放映结束恢复系统栏时保持按钮位置不变。
        .position({ right: `${Math.round(this.getUIContext().vp2px(this.journal.insets.right + 20))}px`,
          bottom: this.journal.insets.bottom + 16 })
        .id('add').accessibilityText('新增记录')
        .onTouch((e: TouchEvent): void => {
          if (e.type === TouchType.Down) { this.addPress = !this.journal.motionReduced }
          else if (e.type === TouchType.Up || e.type === TouchType.Cancel) { this.addPress = false }
        })
        .onClick((): void => this.journal.edit())
        .priorityGesture(LongPressGesture({ duration: 500, repeat: false }).onAction((): void => this.quickEntry()))
      }
      if (this.journal.undoable) { UndoBar({ journal: this.journal, span: this.span }) }
    }.width('100%').height('100%').backgroundColor(paper)
    .onAreaChange((oldArea: Area, area: Area): void => {
      this.span = Number(area.width)
      this.fontScale = (this.getUIContext().getHostContext() as common.UIAbilityContext).config.fontSizeScale ?? 1
      this.updateTitle()
    })
  }

  build() {
    Navigation(this.journal.routes) {
      Column() { this.shelf() }.width('100%').height('100%').padding(this.journal.insets.sides)
        .attributeModifier(new PageFocus(this.journal.openForms > 0))
    }.mode(NavigationMode.Stack).navDestination(this.destination).hideToolBar(true)
    .title({ builder: this.header, height: this.headerHeight }, floatingTitle).titleMode(NavigationTitleMode.Mini).hideBackButton(true)
    .width('100%').height('100%').backgroundColor(paper)
    .onAreaChange((oldArea: Area, area: Area): void => {
      if (this.journal.navWidthVp !== Number(area.width)) { this.journal.frames.updateScreen() }
      this.journal.navWidthVp = Number(area.width)
      this.journal.navHeightVp = Number(area.height)
    })
    .bindContentCover($$this.pickupOpen, this.pickupCover, {
      enableSafeArea: true,
      backgroundColor: '#121110',
      modalTransition: this.journal.motionReduced ? ModalTransition.NONE : ModalTransition.DEFAULT,
      onDisappear: (): void => { this.journal.setOverlay('pickup-home', false) }
    })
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
  @Local private pressing: boolean = false
  @Local private openedHere: boolean = false
  private lastDownAt: number = 0

  @Monitor('journal.detailOpening')
  watchOpening(): void {
    if (this.journal.detailOpening && !this.journal.motionReduced) {
      if (this.journal.selected === this.recordId && Date.now() - this.lastDownAt < 1000) { this.openedHere = true }
    } else {
      this.openedHere = false
      this.pressing = false
    }
  }

  @Computed
  get marker(): string { return this.scene + this.recordId }

  @Computed
  get film(): Film | undefined { return this.journal.byId.get(this.recordId) }

  build() {
    Column() {
      if (this.film) {
        if (this.journal.tickets) {
          TicketCard({ film: this.film, marker: this.marker, lifted: this.journal.lifting === this.marker,
            tear: this.journal.lifting === this.marker ? this.journal.tearProgress : 0,
            tileWidth: this.grid.tile, tall: this.grid.ticketHeight,
            coverWidth: this.grid.coverWidth, tabWidth: this.grid.tabWidth,
            splitPrice: this.grid.splitPrice, showAdmit: this.grid.showAdmit })
        } else {
          PosterTile({ film: this.film, tileWidth: this.grid.tile, marker: this.marker,
            reduced: this.journal.motionReduced || this.journal.reading || !this.journal.foreground || this.journal.pages.length > 0,
            lifted: this.journal.lifting === this.marker })
        }
      }
    }.width(this.grid.tile)
    .scale({ x: this.pressing || (this.openedHere && this.journal.detailOpening) ? 0.97 : 1,
      y: this.pressing || (this.openedHere && this.journal.detailOpening) ? 0.97 : 1 })
    .animation({ duration: 180, curve: Curve.EaseOut })
    .onTouch((e: TouchEvent): void => {
      if (e.type === TouchType.Down && !this.journal.motionReduced) { this.pressing = true; this.lastDownAt = Date.now() }
      else if (e.type === TouchType.Up || e.type === TouchType.Cancel) { this.pressing = false }
    })
    .accessibilityGroup(true).accessibilityText(this.film ? spokenSummary(this.film) : '')
  }
}
