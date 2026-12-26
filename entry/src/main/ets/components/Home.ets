import { LengthMetrics } from '@kit.ArkUI'
import { common } from '@kit.AbilityKit'
import { Journal } from '../model/Journal'
import { FeedRow, HomeFeed, MonthMark, TileLayout } from '../model/HomeFeed'
import { Film, spokenSummary } from '../model/Library'
import { EmptyLibrary, Masthead, Toolbar, YearHeading } from './Masthead'
import { PosterTile } from './Poster'
import { Hero } from './Hero'
import { TicketCard } from './Ticket'
import { canMinimalReveal, minimalRevealScroll } from './TicketMotion'
import { RouteMotion, RoutePose, buildRouteTransition, formRouteNames, motionFor, pose, releaseMotion } from '../model/RouteMotion'
import { accent, amber, confirmDelete, floatingTitle, ink, isDark, line, onAccent, paper, paperTint, RoundAction, surface } from './Design'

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
  @Local private addPress: boolean = false
  private navWidth: number = 0
  private navHeight: number = 0
  private scroller: Scroller = new Scroller()
  private first: number = 0
  private last: number = 0
  private anchorId: string = ''
  private hideTimer: number = -1
  private revealTuneTimer: number = -1
  private repositionTimer: number = -1

  @Computed
  get headerHeight(): number { return this.journal.insets.top + 60 }

  @Computed
  get feed(): HomeFeed {
    return new HomeFeed(this.journal.library, this.span, this.journal.tickets, this.fontScale)
  }

  aboutToAppear(): void {
    this.journal.registerReveal('home', this.revealSource)
  }

  aboutToDisappear(): void {
    clearTimeout(this.hideTimer)
    clearTimeout(this.revealTuneTimer)
    clearTimeout(this.repositionTimer)
    this.journal.unregisterReveal('home', this.revealSource)
  }

  private revealSource = (id: string): boolean => {
    const row = this.feed.index.get(id)
    if (row === undefined) { return false }
    const ui = this.getUIContext()
    const box = ui.getFrameNodeById('feed')
    if (!box || !box.isAttached()) { return false }
    const bpos = box.getPositionToWindowWithTransform()
    const viewBottomVp = bpos.y + ui.px2vp(box.getMeasuredSize().height)
    const node = ui.getFrameNodeById('wall-' + id)
    if (node && node.isAttached()) {
      if (!canMinimalReveal(ui, 'wall-' + id, 'feed', this.headerHeight, 32)) { return false }
      if (!minimalRevealScroll(ui, this.scroller, 'wall-' + id, 'feed', this.headerHeight, '', 32)) { return false }
      this.anchorId = id
      return true
    }
    // Repeat virtualScroll 回收了屏外节点：用 ui.getFrameNodeById 直接查已挂载真实卡片的几何位置估算目标行距离。
    const positions = new Map<number, number>()
    const heights = new Map<number, number>()
    for (const frow of this.feed.rows) {
      for (const fid of frow.ids) {
        if (positions.size >= 16) { break }
        const fn = ui.getFrameNodeById('film-' + fid)
        if (fn && fn.isAttached()) {
          const rIdx = this.feed.index.get(fid)
          if (rIdx !== undefined) {
            positions.set(rIdx, fn.getPositionToWindowWithTransform().y)
            heights.set(rIdx, ui.px2vp(fn.getMeasuredSize().height))
          }
        }
      }
    }
    if (positions.size === 0) { return false }
    let refRow = -1
    let refTop = 0
    let bestDiff = 999999
    positions.forEach((topVp: number, r: number): void => {
      const d = Math.abs(r - row)
      if (d < bestDiff) { bestDiff = d; refRow = r; refTop = topVp }
    })
    if (refRow < 0) { return false }
    let pitch = 0
    positions.forEach((topVp: number, r: number): void => {
      if (r !== refRow && Math.abs(r - refRow) === 1) {
        const p = Math.abs(topVp - refTop)
        if (pitch === 0 || p < pitch) { pitch = p }
      }
    })
    if (pitch < 40) { pitch = (heights.get(refRow) ?? 240) + 18 }
    const estTop = refTop + (row - refRow) * pitch
    // 目标行必须紧邻当前可视范围（上方不超过 1 行、下方顶部不超过屏幕底边下 0.8 行以内）才做最小露出。
    if (estTop + pitch < this.headerHeight - 8 || estTop > viewBottomVp + pitch * 0.8) { return false }

    const savedOffset = this.scroller.currentOffset().yOffset
    const expectedSession = this.journal.detailSession
    const above = estTop < this.headerHeight
    this.scroller.scrollToIndex(row, false, above ? ScrollAlign.START : ScrollAlign.CENTER)
    clearTimeout(this.revealTuneTimer)
    const tune = (attempt: number): void => {
      if (this.journal.detailSession !== expectedSession) {
        this.scroller.scrollTo({ xOffset: 0, yOffset: savedOffset, animation: false })
        return
      }
      // Repeat.virtualScroll 在滚动后需等下一帧挂载新行；近邻行窗口内短间隔重试，超时仍未露出才回滚原位。
      const ok = minimalRevealScroll(ui, this.scroller, 'wall-' + id, 'feed', this.headerHeight, '', 32)
      if (!ok) {
        if (attempt < 5) {
          this.revealTuneTimer = setTimeout((): void => tune(attempt + 1), 32)
        } else {
          this.scroller.scrollTo({ xOffset: 0, yOffset: savedOffset, animation: false })
        }
      }
    }
    this.revealTuneTimer = setTimeout((): void => tune(0), 24)
    this.anchorId = id
    return true
  }

  @Monitor('journal.anchor', 'journal.tickets', 'span', 'fontScale')
  reposition(): void {
    clearTimeout(this.revealTuneTimer)
    clearTimeout(this.repositionTimer)
    const requested = this.journal.anchor
    if (requested) {
      const row = this.feed.index.get(requested)
      this.journal.anchor = ''
      if (row !== undefined && (row < this.first || row > this.last)) {
        this.jumpToRow(row)
      }
      return
    }
    const targetId = this.anchorId
    if (!targetId) { return }
    // 布局切换/字号/宽度变更时延后到 List 与 Repeat.virtualScroll 完成当帧重建后再按需定位，
    // 避免同帧 scrollToIndex 与列数突变叠加导致 ListItem eventHub 锁死。
    this.repositionTimer = setTimeout((): void => {
      const targetRow = this.feed.index.get(targetId)
      if (targetRow !== undefined && (targetRow < this.first || targetRow > this.last)) {
        this.jumpToRow(targetRow)
      }
    }, 48)
  }

  private jumpToRow(row: number): void {
    clearTimeout(this.revealTuneTimer)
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
    Stack({ alignContent: Alignment.TopEnd }) {
      if (this.dragLabel) {
        Text(this.dragLabel).fontSize(14).fontWeight(FontWeight.Medium).fontColor(ink).maxLines(1)
          .backgroundColor(surface).border({ width: 0.8, color: line }).padding({ left: 14, right: 14 })
          .borderRadius(18).height(36)
          .margin({ right: 56 }).offset({ y: Math.max(0, (this.rail - 36) * this.thumb) })
          .hitTestBehavior(HitTestMode.None)
      }
      Stack({ alignContent: Alignment.TopEnd }) {
        Text(this.dragLabel ? '≡' : this.currentYear.toString()).textAlign(TextAlign.Center)
          .fontSize(this.dragLabel ? 18 : 12).fontWeight(FontWeight.Bold).maxLines(1)
          .fontColor(ink).height(36).width(this.dragLabel ? 36 : 54)
          .borderRadius(18).backgroundColor(surface).border({ width: 0.8, color: line }).margin({ right: 5 })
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
    .translate({ x: this.journal.homeMotion.dx, y: this.journal.homeMotion.dy })
    .brightness(1 - 0.16 * this.journal.homeMotion.dim)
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
        .position({ right: 20, bottom: this.journal.insets.bottom + 16 })
        .id('add').accessibilityText('新增记录')
        .onTouch((e: TouchEvent): void => {
          if (e.type === TouchType.Down) { this.addPress = true }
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
    })
  }

  private routeTransition(from: NavContentInfo, to: NavContentInfo,
    operation: NavigationOperation): NavigationAnimatedTransition | undefined {
    const journal = this.journal
    if (journal.motionReduced) { return undefined }
    const fromName = from.name ?? ''
    const toName = to.name ?? ''
    const isPush = operation === NavigationOperation.PUSH
    if ((isPush && toName === 'detail') || (!isPush && fromName === 'detail')) { return undefined }
    if (fromName === 'screening' || toName === 'screening') { return undefined }
    const activeIsForm = formRouteNames.includes(isPush ? toName : fromName)
    if (activeIsForm && journal.largeWindow) { return undefined }
    if ((isPush && to.mode === NavDestinationMode.DIALOG) || (!isPush && from.mode === NavDestinationMode.DIALOG)) { return undefined }
    const w = this.navWidth > 0 ? this.navWidth : 360
    const h = this.navHeight > 0 ? this.navHeight : 800
    const pick = (info: NavContentInfo): RouteMotion | undefined => {
      if (info.name === 'detail') { return undefined }
      if (!info.name) { return journal.homeMotion }
      return motionFor(info.navDestinationId ?? '')
    }
    const fromM = pick(from)
    const toM = pick(to)
    let fromStart: RoutePose
    let toStart: RoutePose
    let fromEnd: RoutePose
    let toEnd: RoutePose
    if (activeIsForm) {
      if (isPush) {
        fromStart = pose(0, 0, 0, 0)
        toStart = pose(0, h, 0, 0)
        fromEnd = pose(0, 0, 1, 0)
        toEnd = pose(0, 0, 0, 0)
      } else {
        fromStart = pose(0, 0, 0, 0)
        toStart = pose(0, 0, 1, 0)
        fromEnd = pose(0, h, 0, 0)
        toEnd = pose(0, 0, 0, 0)
      }
    } else {
      if (isPush) {
        fromStart = pose(0, 0, 0, 0)
        toStart = pose(w, 0, 0, 1)
        fromEnd = pose(-0.22 * w, 0, 1, 0)
        toEnd = pose(0, 0, 0, 0)
      } else {
        fromStart = pose(0, 0, 0, 1)
        toStart = pose(-0.22 * w, 0, 1, 0)
        fromEnd = pose(w, 0, 0, 0)
        toEnd = pose(0, 0, 0, 0)
      }
    }
    const fromId = from.navDestinationId ?? ''
    const cleanUp = (success: boolean): void => {
      if (fromM) { fromM.shadow = 0 }
      if (toM) { toM.shadow = 0 }
      if (!success || (!isPush && !toName) || this.journal.routes.size() === 0) {
        if (!isPush && !toName || this.journal.routes.size() === 0) {
          this.journal.homeMotion.dx = 0
          this.journal.homeMotion.dy = 0
          this.journal.homeMotion.dim = 0
          this.journal.homeMotion.alpha = 1
        }
        if (!success && fromM) {
          fromM.dx = 0; fromM.dy = 0; fromM.dim = 0; fromM.alpha = 1
        }
        if (!success && toM) {
          toM.dx = 0; toM.dy = 0; toM.dim = 0; toM.alpha = 1
        }
      }
      if (!isPush && fromName) { releaseMotion(fromId) }
    }
    return buildRouteTransition(this.getUIContext(), fromM, toM,
      fromStart, toStart, fromEnd, toEnd, 280, cleanUp)
  }

  build() {
    Navigation(this.journal.routes) {
      Column() { this.shelf() }.width('100%').height('100%').padding(this.journal.insets.sides)
        .translate({ x: this.journal.homeMotion.dx, y: this.journal.homeMotion.dy })
        .brightness(1 - 0.16 * this.journal.homeMotion.dim)
    }.mode(NavigationMode.Stack).navDestination(this.destination).hideToolBar(true)
    .title({ builder: this.header, height: this.headerHeight }, floatingTitle).titleMode(NavigationTitleMode.Mini).hideBackButton(true)
    .width('100%').height('100%').backgroundColor(paper)
    .customNavContentTransition((from: NavContentInfo, to: NavContentInfo,
      operation: NavigationOperation): NavigationAnimatedTransition | undefined => {
      return this.routeTransition(from, to, operation)
    })
    .onAreaChange((oldArea: Area, area: Area): void => {
      this.navWidth = Number(area.width)
      this.navHeight = Number(area.height)
      this.journal.navWidthVp = this.navWidth
      this.journal.navHeightVp = this.navHeight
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
    if (this.journal.detailOpening) {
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
            torn: this.journal.tearing === this.marker, tear: this.journal.tearing === this.marker ? this.journal.tearProgress : -1,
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
      if (e.type === TouchType.Down) { this.pressing = true; this.lastDownAt = Date.now() }
      else if (e.type === TouchType.Up || e.type === TouchType.Cancel) { this.pressing = false }
    })
    .accessibilityGroup(true).accessibilityText(this.film ? spokenSummary(this.film) : '')
  }
}
