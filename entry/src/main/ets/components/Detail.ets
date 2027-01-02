import { PathShape, RectShape } from '@kit.ArkUI'
import { common } from '@kit.AbilityKit'
import { Film } from '../model/Library'
import { Journal } from '../model/Journal'
import { FilmSection } from './FilmSection'
import { backdropIndices, CoverImage, Poster } from './Poster'
import { ArchivedTicket } from './TicketImage'
import { DetailPickupCard } from './PickupCode'
import { TicketStub } from './Ticket'
import { confirmDelete, floatingTitle, iconColor, ink, muted, paper, paperTint, themeColor, PageFocus } from './Design'
import { DetailActions } from './DetailActions'
import { HomeShade } from './Masthead'
import {
  alignToPoster, clamp, detailEntryMillis, detailExitMillis, detailPullThreshold, detailReturnDuration, detailShadow,
  DetailFrame, dragDetail, easeInOutCurve, edgeThreshold, edgeWidth, identityFrame, landingCurve, lerp,
  posterWindowVisible, pullCommitVelocity, pullDistance, pullSlop, RectVp, resolveSourceTarget, roundedRectShape,
  segment, SourceTarget, springProgress, ticketEntryMillis, ticketLiftMillis, ticketTearMillis
} from './TicketMotion'

export type MotionMode = 'enter' | 'open' | 'pull' | 'pullCancel' | 'exit'

interface PageSlot {
  index: number
  film: Film
}

// 详情唯一的进度来源：点击、下拉、取消、系统侧滑提交、换场与连续打断都读写这里的标量，
// 所有视觉属性均为这些标量的纯函数，不存在独立的 animateTo 收尾回调改写状态。
@ObservedV2
export class DetailMotion {
  @Trace ready: boolean = false
  @Trace mode: MotionMode = 'enter'
  @Trace open: number = 0
  @Trace pull: number = 0
  @Trace dragX: number = 0
  @Trace dragY: number = 0
  @Trace close: number = 0
  @Trace pagePos: number = 0
  @Trace wide: boolean = false
  @Trace stageW: number = 365
  @Trace stageH: number = 800
  @Trace originWinX: number = 0
  @Trace originWinY: number = 0

  @Trace posterLocal: RectVp = { x: 77, y: 110, width: 210, height: 315 }
  @Trace source?: SourceTarget = undefined
  @Trace target?: SourceTarget = undefined

  @Trace flyFilm?: Film = undefined
  @Trace flyPage: number = 0
  @Trace private scrollOffsets: Map<string, number> = new Map<string, number>()

  pageCorner(): number { return this.wide ? 15 : 13 }

  setScrollTop(id: string, top: number): void {
    const offset = Math.max(0, top)
    if (this.mode === 'enter' && this.flyFilm?.record.id === id) {
      const r = this.posterLocal
      this.posterLocal = { x: r.x, y: r.y + this.scrollTopOf(id) - offset, width: r.width, height: r.height }
    }
    this.scrollOffsets.set(id, offset)
  }

  scrollTopOf(id: string): number {
    return this.scrollOffsets.get(id) ?? 0
  }

  @Computed
  get flyVisible(): boolean { return !!this.source }

  private localRect(rect: RectVp): RectVp {
    return { x: rect.x - this.originWinX, y: rect.y - this.originWinY, width: rect.width, height: rect.height }
  }

  @Computed
  get flyRect(): RectVp {
    const r = this.posterLocal
    return { x: r.x + (this.flyPage - this.pagePos) * this.stageW, y: r.y, width: r.width, height: r.height }
  }

  @Computed
  get progress(): number {
    return this.ready ? this.open * (1 - this.frame.landing) : 0
  }

  // 展开、跟手和收回顺次叠加。松手时保留原来的位移和缩放，以该帧为收回起点。
  @Computed
  get frame(): DetailFrame {
    const w = this.stageW
    const h = this.stageH
    const f = identityFrame(w, h)
    if (!this.ready) {
      f.paperAlpha = 0
      f.alpha = 0
      return f
    }
    if (this.open < 1) {
      if (this.source) {
        alignToPoster(f, this.posterLocal, this.localRect(this.source.rect), this.source.leftCorner,
          this.source.rightCorner, 1 - this.open)
        f.paperAlpha = segment(this.open, 0, 0.18)
      } else {
        f.ty = 36 * (1 - this.open)
        f.paperAlpha = segment(this.open, 0, 0.5)
        f.alpha = segment(this.open, 0.05, 0.55)
      }
    }
    if (this.pull > 0 || this.dragX !== 0 || this.dragY !== 0) {
      dragDetail(f, w, h, this.pull, this.dragX, this.dragY)
    }
    if (this.close > 0) {
      const a = landingCurve(this.close)
      f.landing = a
      f.elevation *= 1 - a
      if (this.target) {
        alignToPoster(f, this.flyRect, this.localRect(this.target.rect), this.target.leftCorner,
          this.target.rightCorner, a)
        f.paperAlpha *= 1 - segment(a, 0.85, 1)
      } else {
        // 落点不可见时在原处淡出，保留底页的滚动位置。
        f.tx += w / 2 * f.scaleX * 0.12 * a
        f.ty += (h / 2 * f.scaleY * 0.12 + 110) * a
        f.scaleX *= 1 - 0.12 * a
        f.scaleY *= 1 - 0.12 * a
        f.alpha *= 1 - a
        f.paperAlpha *= 1 - a
      }
    }
    return f
  }

  @Computed
  get ticketReady(): boolean { return this.open >= 0.48 }

  @Computed
  get factsReady(): boolean { return this.open >= 0.91 }

  @Computed
  get infoEntry(): number { return easeInOutCurve(segment(this.open, 0.58, 0.98)) }

  @Computed
  get infoAlpha(): number {
    return this.infoEntry * (1 - this.pull) * (1 - easeInOutCurve(segment(this.close, 0, 0.36)))
  }

  flyCorner(left: boolean): number {
    if (!this.source) { return this.pageCorner() }
    const radius = lerp(left ? this.source.leftCorner : this.source.rightCorner, this.pageCorner(), this.open)
    const drag = radius * (1 - 0.14 * this.pull)
    if (!this.target) { return drag }
    return lerp(drag, left ? this.target.leftCorner : this.target.rightCorner, this.frame.landing)
  }

  flyLift(): number {
    const lift = lerp(this.source?.lift ?? 0, this.wide ? 23 : 24, this.open) * (1 - 0.14 * this.pull)
    return this.target ? lerp(lift, this.target.lift, this.frame.landing) : lift
  }

  badgeAlpha(): number {
    return this.source?.kind === 'hero' ? 0 : 1 - segment(this.progress, 0, 0.35)
  }

  // 详情页内某场次海报是否让位给飞行封面隐藏。
  posterHidden(id: string): boolean {
    return this.flyVisible && this.flyFilm?.record.id === id
  }

  // 只有命中策略真正改变时才更新 NavDestination，保留按下中的标题栏按钮。
  @Computed
  get exiting(): boolean {
    return this.mode === 'exit'
  }

  @Computed
  get actionsVisible(): boolean {
    return this.mode !== 'exit' && this.mode !== 'pull'
  }
}

@ComponentV2
struct DetailPageContent {
  @Require @Param film: Film
  @Require @Param journal: Journal
  @Require @Param motion: DetailMotion
  @Param wide: boolean = false
  @Event onScrollTop: (id: string, top: number) => void = (): void => {}

  private scroller: Scroller = new Scroller()

  @Computed
  get liveFilm(): Film {
    return this.journal.byId.get(this.film.record.id) ?? this.film
  }

  @Builder
  info() {
    Column() {
      Text(this.liveFilm.record.title).fontWeight(FontWeight.Bold).fontSize(this.wide ? 34 : 26).fontColor(ink)
        .lineHeight(this.wide ? 41 : 33).textAlign(this.wide ? TextAlign.Start : TextAlign.Center).id('title-' + this.liveFilm.record.id)
      if (this.liveFilm.posterCaption) {
        Text(this.liveFilm.posterCaption).fontColor(muted).fontSize(13).margin({ top: 7 }).textAlign(this.wide ? TextAlign.Start : TextAlign.Center)
      }
      if (this.motion.ticketReady) {
        Column() {
          DetailPickupCard({
            film: this.liveFilm,
            revision: this.journal.photoRevision,
            reduced: this.journal.motionReduced,
            insets: this.journal.insets,
            onOpenChange: (open: boolean): void => { this.journal.setOverlay('pickup-detail', open) }
          })
          TicketStub({ film: this.liveFilm })
        }.width('100%').margin({ top: 26 })
      }
      if (this.motion.factsReady) {
        ArchivedTicket({ recordId: this.liveFilm.record.id, revision: this.journal.photoRevision,
          reduced: this.journal.motionReduced })
        FilmSection({ journal: this.journal, film: this.liveFilm }).margin({ top: 18 })
        Row({ space: 7 }) {
          Image($r('app.media.remove')).width(18).height(18).colorFilter(iconColor(this.getUIContext(), $r('app.color.remove')))
          Text('删除这条记录').fontSize(15).fontColor('#D84536')
        }.height(48).margin({ top: 24 }).id('delete-' + this.liveFilm.record.id)
        .onClick((): void => confirmDelete(this.getUIContext(), this.journal, this.liveFilm))
      }
    }.width('100%').constraintSize({ maxWidth: 520 }).alignItems(this.wide ? HorizontalAlign.Start : HorizontalAlign.Center)
    .translate({ y: 16 * (1 - this.motion.infoEntry) }).opacity(this.motion.infoAlpha)
  }

  build() {
    Scroll(this.scroller) {
      if (this.wide) {
        Row({ space: 48 }) {
          Poster({ film: this.liveFilm, posterWidth: 320, corner: 15, lift: 23, pixels: 500 })
            .opacity(this.motion.posterHidden(this.liveFilm.record.id) ? 0 : 1)
            .id('detailPoster-' + this.liveFilm.record.id).onClick((): void => this.journal.pickPoster(this.liveFilm.record.title))
          Column() { this.info() }.layoutWeight(1).constraintSize({ maxWidth: 520 })
        }.width('100%').constraintSize({ maxWidth: 1000 }).alignItems(VerticalAlign.Top)
        .justifyContent(FlexAlign.Center).padding({ left: this.journal.insets.left + 32, right: this.journal.insets.right + 32,
          top: this.journal.insets.top + 72, bottom: this.journal.insets.bottom + 38 })
      } else {
        Column({ space: 26 }) {
          Poster({ film: this.liveFilm, posterWidth: 210, corner: 13, lift: 24, pixels: 500 })
            .opacity(this.motion.posterHidden(this.liveFilm.record.id) ? 0 : 1)
            .id('detailPoster-' + this.liveFilm.record.id).onClick((): void => this.journal.pickPoster(this.liveFilm.record.title))
          this.info()
        }.width('100%').padding({ left: this.journal.insets.left + 20, right: this.journal.insets.right + 20,
          top: this.journal.insets.top + 72, bottom: this.journal.insets.bottom + 38 })
      }
    }.id('detailScroll-' + this.liveFilm.record.id).scrollBar(BarState.Off).align(Alignment.Top).width('100%').height('100%')
    .initialOffset({ yOffset: this.motion.scrollTopOf(this.film.record.id) })
    .edgeEffect(EdgeEffect.None)
    .enableScrollInteraction(this.motion.actionsVisible)
    .hitTestBehavior(this.motion.exiting ? HitTestMode.None : HitTestMode.Default)
    .onDidScroll((): void => {
      this.onScrollTop(this.film.record.id, this.scroller.currentOffset()?.yOffset ?? 0)
    })
  }
}

// 翻页容器外的公共背景：按相邻两页实际偏移混色，中途反向时随 pagePos 原路回退。
@ComponentV2
struct DetailBackdrop {
  @Require @Param motion: DetailMotion
  @Require @Param pages: Film[]
  @Require @Param pageOffset: number
  @Require @Param shade: number

  @Builder
  pageLayer(index: number) {
    if (this.pages[index]) {
      Stack() {
        if (this.pages[index].poster?.poster) {
          CoverImage({ path: this.pages[index].poster?.poster ?? '', pixels: 500, backdrop: true })
            .scale({ x: 1.2, y: 1.2 })
        }
      }.width('100%').height(560).position({ x: 0, y: 0 }).clip(true)
      .linearGradient({ angle: 180, colors: [[this.pages[index].topColor, 0], [this.pages[index].bottomColor, 1]] })
      .opacity(Math.min(1, 1 + this.pageOffset - index))
      .hitTestBehavior(HitTestMode.None)
    }
  }

  private backdropColorOpacity(): number {
    const base = (themeColor(this.getUIContext(), ink) & 255) > 128 ? 0.7 : 0.5
    return base * (1 - 0.75 * this.shade)
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.pages.length > 0) {
        Stack({ alignContent: Alignment.TopStart }) {
          Repeat<number>(backdropIndices(this.pageOffset)).each((page: RepeatItem<number>) => {
            this.pageLayer(page.item)
          }).key((index: number): string => this.pages[index].record.id)
        }.width('100%').height(560).position({ x: 0, y: 0 })
        // 先混合两页再整体着色，旧页移除时才不会改变纸面亮度。
        .renderGroup(true).opacity(this.backdropColorOpacity())
        .hitTestBehavior(HitTestMode.None)

        // 保留渐变末端的完整纸色，背景混色只作用于上方的海报层。
        Row().width('100%').height(560).position({ x: 0, y: 0 })
          .linearGradient({ angle: 180, colors: [
            [paperTint(this.getUIContext(), '85'), 0], [paperTint(this.getUIContext(), '00'), .16],
            [paperTint(this.getUIContext(), '4D'), .55], [paperTint(this.getUIContext(), 'FF'), 1]
          ] }).hitTestBehavior(HitTestMode.None)
      }
    }.width('100%').height(560).clip(true).opacity(this.motion.frame.paperAlpha).hitTestBehavior(HitTestMode.None)
  }
}

@ComponentV2
struct FlyingPosterView {
  @Require @Param motion: DetailMotion

  // 普通海报保持静止布局，仅变换图层。票根从窄封面变为海报时，按实时宽高比裁切原图。
  @Computed
  get coverHeight(): number {
    return this.motion.source?.kind === 'ticket' ?
      this.motion.flyRect.height * this.motion.frame.scaleY / this.motion.frame.scaleX : 0
  }

  @Computed
  get shadowRadius(): number { return this.motion.flyLift() / this.motion.frame.scaleX }

  private radii(): BorderRadiuses {
    const lc = this.motion.flyCorner(true) / this.motion.frame.scaleX
    const rc = this.motion.flyCorner(false) / this.motion.frame.scaleX
    return { topLeft: lc, bottomLeft: lc, topRight: rc, bottomRight: rc }
  }

  build() {
    if (this.motion.flyVisible && this.motion.flyFilm) {
      Stack({ alignContent: Alignment.TopStart }) {
        Poster({ film: this.motion.flyFilm!, posterWidth: this.motion.flyRect.width, posterHeight: this.coverHeight,
          badgeAlpha: this.motion.badgeAlpha(), inFlight: true, corner: 0, lift: 0, pixels: 500 })
      }
      .width(this.motion.flyRect.width).height(this.coverHeight || this.motion.flyRect.height)
      .borderRadius(this.radii()).clip(true)
      .shadow({ radius: this.shadowRadius, offsetY: this.shadowRadius * 0.48, color: '#38000000' })
      .scale({ x: this.motion.frame.scaleX, y: this.motion.frame.scaleX, centerX: 0, centerY: 0 })
      .translate({ x: this.motion.flyRect.x * this.motion.frame.scaleX, y: this.motion.flyRect.y * this.motion.frame.scaleY })
      .opacity(this.motion.frame.alpha)
      .hitTestBehavior(HitTestMode.None).accessibilityLevel('no-hide-descendants').id('detailFlyingPoster')
    }
  }
}

@ComponentV2
export struct Detail {
  @Require @Param journal: Journal
  @Local motion: DetailMotion = new DetailMotion()
  @Local positionIndex: number = 0
  @Local private adjacentPages: number = 0
  @Local wide: boolean = false

  private alive: boolean = false
  private session: number = 0
  @Local private popScheduled: boolean = false

  private frameCb = (): void => { this.onFrame() }

  private enterStartMs: number = 0
  private liftDelay: number = 0
  private enterDurMs: number = detailEntryMillis

  private cancelStartMs: number = 0
  private cancelFromPull: number = 0
  private cancelFromOpen: number = 0
  private cancelFromX: number = 0
  private cancelFromY: number = 0
  private cancelFromClose: number = 0

  private exitStartMs: number = 0
  private exitFromClose: number = 0
  private exitFromTear: number = 0
  private exitDurMs: number = detailExitMillis

  private pageAnimActive: boolean = false
  private pageFrom: number = 0
  private pageTo: number = 0
  private pageStartMs: number = 0
  private pageDurMs: number = 300

  // 下拉手势跟踪
  private pullTracking: boolean = false
  private pullActive: boolean = false
  private pullStartX: number = 0
  private pullStartY: number = 0
  private pullFromEdge: boolean = false
  private canPullDown: boolean = false
  private pullSample: number = 0
  private pullSampleTime: number = 0
  private pullPrevious: number = 0
  private pullPreviousTime: number = 0
  private pullBaseX: number = 0
  private pullBaseY: number = 0
  private pullBaseOffset: number = 0
  private pullTotalVp: number = 0
  private gestureLock: string = ''

  // 横翻手势跟踪
  private pageDragStartPos: number = 0
  private lastStageW: number = 0
  private lastStageH: number = 0
  private pendingLanding?: () => void

  aboutToAppear(): void {
    this.alive = true
    this.session = this.journal.detailSession
    this.focusSelection()
    this.motion.pagePos = this.positionIndex
    const initW = this.journal.navWidthVp > 0 ? this.journal.navWidthVp : this.windowWidthVp()
    const initH = this.journal.navHeightVp > 0 ? this.journal.navHeightVp : this.windowHeightVp()
    if (initW > 0 && initH > 0) {
      this.motion.stageW = initW
      this.motion.stageH = initH
      this.wide = initW >= 768
      this.motion.wide = this.wide
      this.motion.posterLocal = this.expectedPosterLocal(initW, this.wide)
    }
    this.journal.lifting = ''
    this.journal.tearProgress = 0
  }

  aboutToDisappear(): void {
    this.alive = false
    this.stopClock()
    if (this.session === this.journal.detailSession || !this.journal.pages.length) {
      this.releaseHidden()
    }
  }

  private releaseHidden(): void {
    this.journal.detailOpening = false
    this.journal.lifting = ''
    this.journal.tearProgress = 0
  }

  private hideSource(marker: string): void {
    this.journal.lifting = marker
  }

  private windowWidthVp(): number {
    try {
      const ui = this.getUIContext()
      const win = (ui.getHostContext() as common.UIAbilityContext).windowStage.getMainWindowSync()
      return ui.px2vp(win.getWindowProperties().windowRect.width)
    } catch {
      return this.motion.stageW
    }
  }

  private windowHeightVp(): number {
    try {
      const ui = this.getUIContext()
      const win = (ui.getHostContext() as common.UIAbilityContext).windowStage.getMainWindowSync()
      return ui.px2vp(win.getWindowProperties().windowRect.height)
    } catch {
      return this.motion.stageH
    }
  }

  private focusSelection(): void {
    this.positionIndex = Math.max(0, this.journal.detailIndex())
  }

  private currentFilm(): Film | undefined {
    return this.journal.pages[this.positionIndex] ?? this.journal.byId.get(this.journal.selected)
  }

  private measureSource(id: string): SourceTarget | undefined {
    const ui = this.getUIContext()
    return resolveSourceTarget(ui, this.journal.origin, this.journal.originPage, id, this.journal.tickets,
      this.journal.insets, this.windowWidthVp(), this.windowHeightVp())
  }

  private measureDetailPosterLocal(): RectVp {
    const film = this.currentFilm()
    const ui = this.getUIContext()
    if (film) {
      const node = ui.getFrameNodeById('detailPoster-' + film.record.id)
      if (node && node.isAttached()) {
        const size = node.getMeasuredSize()
        const pos = node.getPositionToWindowWithTransform()
        const f = this.motion.frame
        const sx = Math.max(0.01, f.scaleX)
        const sy = Math.max(0.01, f.scaleY)
        // getMeasuredSize() 返回未变换布局尺寸（px），不随 scale 改变。
        const w = ui.px2vp(size.width)
        const h = ui.px2vp(size.height)
        const x = (pos.x - this.motion.originWinX - f.tx) / sx
        const y = (pos.y - this.motion.originWinY - f.ty) / sy
        return { x: x, y: y, width: w, height: h }
      }
    }
    return this.motion.posterLocal
  }

  private expectedPosterLocal(w: number, wide: boolean): RectVp {
    const ins = this.journal.insets
    if (wide) {
      const rowW = Math.min(w, 1000)
      const rowLeft = (w - rowW) / 2
      const extra = Math.max(0, rowW - ins.left - ins.right - 64 - 320 - 48 - 520)
      return { x: rowLeft + ins.left + 32 + extra / 2, y: ins.top + 72, width: 320, height: 480 }
    }
    return { x: (w + ins.left - ins.right - 210) / 2, y: ins.top + 72, width: 210, height: 315 }
  }

  private updatePosterLocal(): void {
    // 仅在页面未做下拉/收束缩放时采样静止布局位置，避免把变换结果反复当布局结果。
    const f = this.motion.frame
    const untransformed = Math.abs(f.scaleX - 1) < 0.001 && Math.abs(f.tx) < 0.5 && Math.abs(f.ty) < 0.5
    if (untransformed && !this.motion.exiting && this.motion.pagePos === this.positionIndex) {
      const r = this.measureDetailPosterLocal()
      const expectedW = this.wide ? 320 : 210
      if (r.width > 20 && r.height > 20 && Math.abs(r.width - expectedW) < 2) {
        this.motion.posterLocal = r
      }
    }
  }

  private onStageArea(area: Area): void {
    const w = Number(area.width)
    const h = Number(area.height)
    if (w <= 0 || h <= 0) { return }
    const ui = this.getUIContext()
    const node = ui.getFrameNodeById('detailStage')
    if (node) {
      // 未做平移缩放时读取容器在窗口中的基准位置。
      if (this.motion.mode === 'open' || this.motion.open <= 0.001) {
        const pos = node.getPositionToWindowWithTransform()
        if (Math.abs(pos.x) < 40) {
          this.motion.originWinX = pos.x
          this.motion.originWinY = pos.y
        }
      }
    }
    const sizeChanged = Math.abs(w - this.motion.stageW) > 1 || Math.abs(h - this.motion.stageH) > 1
    const changed = this.lastStageW > 0 && (Math.abs(w - this.lastStageW) > 20 || Math.abs(h - this.lastStageH) > 20)
    this.motion.stageW = w
    this.motion.stageH = h
    this.wide = w >= 768
    this.motion.wide = this.wide
    this.lastStageW = w
    this.lastStageH = h

    if (!this.motion.ready) {
      // 先按当前实际容器尺寸计算精确目标落点；若未发生尺寸跳变再读已挂载节点微调。
      this.motion.posterLocal = this.expectedPosterLocal(w, this.wide)
      if (!sizeChanged) { this.updatePosterLocal() }
      this.motion.ready = true
      this.startInitialEntry()
      return
    }
    if (sizeChanged) {
      this.motion.posterLocal = this.expectedPosterLocal(w, this.wide)
    } else {
      this.updatePosterLocal()
    }
    if (changed) {
      this.stopGestures()
      this.motion.pagePos = this.positionIndex
      if (this.motion.exiting) {
        this.motion.open = 1
        this.beginExit()
      } else {
        this.finishEntry()
      }
    }
  }

  private stopGestures(): void {
    this.pageAnimActive = false
    this.gestureLock = ''
    this.pullTracking = false
    this.pullActive = false
  }

  private resetDrag(): void {
    this.motion.pull = 0
    this.motion.dragX = 0
    this.motion.dragY = 0
    this.motion.close = 0
    this.motion.target = undefined
  }

  private startInitialEntry(): void {
    this.journal.detailBarVisible = this.journal.originPage === 'home'
    const film = this.currentFilm()
    if (!film || this.journal.motionReduced) {
      this.finishEntry()
      return
    }
    const src = this.measureSource(film.record.id)
    this.motion.flyFilm = film
    this.motion.flyPage = this.positionIndex
    this.motion.source = src
    if (src) {
      this.hideSource(this.journal.origin + film.record.id)
    }
    this.motion.mode = 'enter'
    this.motion.open = 0
    this.liftDelay = src?.kind === 'ticket' ? ticketLiftMillis : 0
    this.enterDurMs = src?.kind === 'ticket' ? ticketEntryMillis : detailEntryMillis
    this.enterStartMs = this.journal.frames.timeMs
    this.startClock()
  }

  // 原卡再次点开时反向续播。切换场次时从新卡的实际位置起飞。
  @Monitor('journal.detailSession')
  onSessionChange(): void {
    if (!this.alive || this.journal.detailSession === this.session) { return }
    this.session = this.journal.detailSession
    this.pendingLanding = undefined
    this.popScheduled = false
    this.stopGestures()
    this.focusSelection()
    this.motion.pagePos = this.positionIndex
    if (this.motion.exiting && this.motion.flyVisible && !this.journal.motionReduced &&
      this.journal.lifting === this.journal.origin + this.journal.selected) {
      this.startPullCancel()
      return
    }
    this.releaseHidden()
    this.resetDrag()
    this.motion.posterLocal = this.expectedPosterLocal(this.motion.stageW, this.wide)
    this.journal.detailOpening = true
    this.startInitialEntry()
  }

  // 编辑、删除、同步或筛选使 pages 变化：重新确认场次 ID 与来源，不再次展开。
  @Monitor('journal.pages')
  onPagesChange(): void {
    if (!this.alive || this.popScheduled || this.session !== this.journal.detailSession) { return }
    const pages = this.journal.pages
    if (pages.length === 0) {
      this.completeExit()
      return
    }
    const idx = this.journal.detailIndex()
    const targetIdx = idx >= 0 ? idx : clamp(this.positionIndex, 0, pages.length - 1)
    this.positionIndex = targetIdx
    if (!this.pageAnimActive && this.gestureLock !== 'swipe') {
      this.motion.pagePos = targetIdx
    }
    this.journal.selected = pages[targetIdx].record.id
    // 若正在飞行交接且场次已变，立即释放隐藏卡片。
    if (this.motion.flyVisible && this.motion.flyFilm?.record.id !== this.journal.selected && !this.motion.exiting) {
      this.finishEntry()
    }
    setTimeout((): void => {
      if (this.alive && this.motion.mode === 'open') { this.updatePosterLocal() }
    }, 50)
  }

  private finishEntry(): void {
    this.adjacentPages = 2
    this.motion.open = 1
    this.resetDrag()
    this.motion.mode = 'open'
    this.motion.source = undefined
    this.motion.flyFilm = undefined
    this.releaseHidden()
    this.updatePosterLocal()
    this.stopClockIfIdle()
  }

  // 取消下拉或返回继续展开。
  private startPullCancel(): void {
    if (this.journal.motionReduced) {
      this.motion.pagePos = this.positionIndex
      this.finishEntry()
      return
    }
    if (this.motion.pagePos !== this.positionIndex) { this.animatePageTo(this.positionIndex) }
    this.motion.mode = 'pullCancel'
    this.cancelFromPull = this.motion.pull
    this.cancelFromOpen = this.motion.open
    this.cancelFromX = this.motion.dragX
    this.cancelFromY = this.motion.dragY
    this.cancelFromClose = this.motion.close
    this.cancelStartMs = this.journal.frames.timeMs
    this.startClock()
  }

  private startClock(): void {
    if (this.alive) { this.journal.frames.start(this.frameCb) }
  }

  private stopClock(): void {
    this.pendingLanding = undefined
    this.journal.frames.stop(this.frameCb)
  }

  private stopClockIfIdle(): void {
    const busyAnim = this.motion.mode === 'enter' || this.motion.mode === 'pullCancel' || this.motion.exiting || this.pageAnimActive
    if (!busyAnim && !this.pendingLanding) { this.stopClock() }
  }

  private onFrame(): void {
    if (!this.alive || this.session !== this.journal.detailSession) { return }
    if (this.popScheduled) { this.popDetail(); return }
    if (this.pendingLanding) {
      this.pendingLanding()
      return
    }
    const now = this.journal.frames.timeMs

    // 海报到位后分帧预排相邻页，提前横滑时由手势直接挂载。
    if (this.adjacentPages < 2 && !this.motion.exiting && this.motion.open >= (this.adjacentPages ? 0.997 : 0.987)) {
      this.adjacentPages++
    }

    // 横翻连续位置推进
    if (this.pageAnimActive) {
      const t = clamp((now - this.pageStartMs) / this.pageDurMs, 0, 1)
      this.motion.pagePos = lerp(this.pageFrom, this.pageTo, landingCurve(t))
      this.syncPageSelection()
      if (t >= 1) {
        this.motion.pagePos = this.pageTo
        this.pageAnimActive = false
        this.syncPageSelection()
        this.updatePosterLocal()
      }
    }

    if (this.motion.mode === 'enter') {
      const elapsed = now - this.enterStartMs
      const t = (elapsed - this.liftDelay) / this.enterDurMs
      this.motion.open = springProgress(t, 0.90)
      if (this.liftDelay > 0) {
        this.journal.tearProgress = this.motion.open >= 0.98 ? 0 : easeInOutCurve(elapsed / ticketTearMillis)
      }
      if (t >= 1) {
        this.finishEntry()
        return
      }
    } else if (this.motion.mode === 'pullCancel') {
      const t = (now - this.cancelStartMs) / detailReturnDuration
      if (t >= 1) {
        this.finishEntry()
        return
      }
      const rest = 1 - springProgress(t, 0.88)
      this.motion.pull = this.cancelFromPull * rest
      this.motion.dragX = this.cancelFromX * rest
      this.motion.dragY = this.cancelFromY * rest
      this.motion.open = lerp(1, this.cancelFromOpen, rest)
      this.motion.close = this.cancelFromClose * rest
    } else if (this.motion.exiting) {
      const t = clamp((now - this.exitStartMs) / this.exitDurMs, 0, 1)
      this.trackLanding()
      this.motion.close = lerp(this.exitFromClose, 1, t)
      if (this.exitFromTear > 0) {
        this.journal.tearProgress = this.exitFromTear * (1 - this.motion.frame.landing)
      }
      if (t >= 1) { this.completeExit(); return }
    }
    this.stopClockIfIdle()
  }

  private completeExit(): void {
    if (this.popScheduled || !this.alive || this.session !== this.journal.detailSession) { return }
    this.popScheduled = true
    this.releaseHidden()
    if (this.journal.detailBarVisible) {
      // 先让同一帧里的原卡、渐变和顶栏一起接手。下一显示帧只移除透明的详情页。
      this.journal.detailBarVisible = false
      this.startClock()
      return
    }
    this.popDetail()
  }

  private popDetail(): void {
    this.stopClock()
    const names = this.journal.routes.getAllPathName()
    if (names[names.length - 1] === 'detail') {
      this.journal.routes.pop(false)
    } else {
      this.journal.routes.removeByName('detail')
    }
  }

  // 侧滑提交、返回按钮与下拉松手共用当前画面。
  private requestDismiss(): void {
    if (!this.alive || this.popScheduled || this.motion.exiting) { return }
    this.stopGestures()
    if (this.journal.motionReduced) {
      this.completeExit()
      return
    }
    this.prepareExitLanding(this.motion.mode !== 'open')
  }

  // 下拉已露出底页，只能使用眼前的落点。点按返回可在纸面遮挡期间预先露出相邻卡。
  private prepareExitLanding(fromPull: boolean): void {
    const film = this.currentFilm()
    if (!film) {
      this.beginExit()
      return
    }
    const id = film.record.id
    const target = this.measureSource(id)
    const prefix = this.journal.origin
    const fromList = prefix === 'wall-' || prefix === 'found-' || prefix === 'visits-' || prefix === 'venue-'
    if (target || fromPull || !fromList || !this.journal.revealSource(this.journal.originPage, id)) {
      this.finishExitLanding(target)
      return
    }

    // 底页滚到目标行后，在首次能读到卡片位置的显示帧开始收回。
    const deadline = this.journal.frames.timeMs + 240
    this.pendingLanding = (): void => {
      const selected = this.journal.selected
      const landing = this.measureSource(selected)
      if (landing || selected !== id || this.journal.frames.timeMs >= deadline) {
        this.finishExitLanding(landing)
      }
    }
    this.startClock()
  }

  private finishExitLanding(target: SourceTarget | undefined): void {
    if (!this.alive || this.popScheduled) { return }
    const film = this.currentFilm()
    if (!target || !film) {
      this.beginExit()
      return
    }
    if (!this.motion.flyVisible) {
      const poster = this.measureDetailPosterLocal()
      const safe = this.journal.insets
      if (!posterWindowVisible(poster, this.motion.stageW, this.motion.stageH, safe.top, safe.bottom)) {
        this.beginExit()
        return
      }
      this.motion.posterLocal = poster
      this.motion.flyFilm = film
      this.motion.flyPage = this.motion.pagePos
      this.motion.source = target
    }
    this.hideSource(this.journal.origin + film.record.id)
    this.beginExit(target)
  }

  private beginExit(target?: SourceTarget): void {
    this.pendingLanding = undefined
    this.motion.target = target
    this.motion.mode = 'exit'
    this.exitStartMs = this.journal.frames.timeMs
    this.exitFromClose = this.motion.close
    this.exitFromTear = this.journal.tearProgress
    this.exitDurMs = Math.max(50, (detailExitMillis - 100 * this.motion.pull) *
      (1 - this.exitFromClose) * Math.max(0.25, this.motion.open))
    this.startClock()
  }

  // 退场期间底页已可滚动。只跟踪被隐藏的那张卡，避免落到复用的相邻行。
  private trackLanding(): void {
    const target = this.motion.target
    if (!target || !this.journal.lifting) { return }
    const node = this.getUIContext().getFrameNodeById(this.journal.lifting)
    if (!node || !node.isAttached()) { return }
    const pos = node.getPositionToWindowWithTransform()
    if (Math.abs(pos.x - target.rect.x) < 0.25 && Math.abs(pos.y - target.rect.y) < 0.25) { return }
    const rect: RectVp = { x: pos.x, y: pos.y, width: target.rect.width, height: target.rect.height }
    this.motion.target = { rect: rect, kind: target.kind, lift: target.lift,
      leftCorner: target.leftCorner, rightCorner: target.rightCorner }
  }

  // 使用系统事件时间，采样最近约 40 至 80 ms 的位移。
  private sampleSpeed(event: BaseEvent, distance: number): number {
    const now = event.timestamp / 1e6
    if (!this.pullActive) {
      this.pullSample = 0
      this.pullPrevious = 0
      this.pullSampleTime = now
      this.pullPreviousTime = now
      return 0
    }
    const dt = now - this.pullPreviousTime
    const speed = dt > 0 ? (distance - this.pullPrevious) * 1000 / dt : 0
    if (now - this.pullSampleTime >= 40) {
      this.pullPrevious = this.pullSample
      this.pullPreviousTime = this.pullSampleTime
      this.pullSample = distance
      this.pullSampleTime = now
    }
    return speed
  }

  // 在按下时记录正文位置。一次触摸只交给下拉、左缘返回、正文滚动或横翻其中之一。
  private trackPullTouch(event: TouchEvent): void {
    const finger = event.changedTouches[0]
    if (!finger || !this.alive || !this.journal.pages.length || this.motion.exiting) { return }
    if (event.type === TouchType.Down) {
      if (this.gestureLock || event.touches.length > 1) { return }
      this.pullStartX = finger.windowX
      this.pullStartY = finger.windowY
      this.canPullDown = this.pullStartY <= 150 || this.currentScrollerOffset() <= 1
      this.pullTracking = this.canPullDown || this.pullStartX <= edgeWidth
      this.sampleSpeed(event, 0)
      return
    }
    if (!this.pullTracking) { return }
    const released = event.type === TouchType.Up
    let flick = false
    if (event.type === TouchType.Move || released) {
      const dx = finger.windowX - this.pullStartX
      const dy = finger.windowY - this.pullStartY
      if (!this.pullActive) {
        this.pullFromEdge = this.pullStartX <= edgeWidth && dx > pullSlop && dx > Math.abs(dy) * 1.15
        const down = this.canPullDown && dy > pullSlop && dy > Math.abs(dx) * 1.15
        if (!this.pullFromEdge && !down) {
          if (released || Math.max(Math.abs(dx), Math.abs(dy)) > pullSlop) { this.pullTracking = false }
          return
        }
        this.pullActive = true
        this.gestureLock = 'pull'
        this.pageAnimActive = false
        this.pullBaseOffset = this.motion.pull * pullDistance
        this.pullBaseX = this.motion.dragX
        this.pullBaseY = this.motion.dragY
        this.motion.mode = 'pull'
        this.stopClock()
      }
      const distance = this.pullFromEdge ? dx : dy
      flick = this.sampleSpeed(event, distance) > pullCommitVelocity
      this.pullTotalVp = Math.max(0, this.pullBaseOffset + distance)
      if (!this.journal.motionReduced) {
        this.motion.pull = clamp(this.pullTotalVp / pullDistance, 0, 1)
        this.motion.dragX = this.pullFromEdge ? Math.max(0, this.pullBaseX + dx * 0.78) : this.pullBaseX + dx * 0.35
        this.motion.dragY = this.pullFromEdge ? this.pullBaseY + dy * 0.25 : Math.max(0, this.pullBaseY + dy * 0.85)
      }
      if (!released) { return }
    }
    this.pullTracking = false
    if (!this.pullActive) { return }
    this.pullActive = false
    this.gestureLock = ''
    const threshold = this.pullFromEdge ? edgeThreshold : detailPullThreshold
    if (released && (this.pullTotalVp > threshold || (this.pullTotalVp > pullSlop * 1.5 && flick))) {
      this.requestDismiss()
    } else {
      this.startPullCancel()
    }
  }

  private currentScrollerOffset(): number {
    return this.motion.scrollTopOf(this.journal.selected)
  }

  @Computed
  get pageOffset(): number { return clamp(this.motion.pagePos, 0, Math.max(0, this.journal.pages.length - 1)) }

  // 每页独立保留滚动位置，跨页时背景和状态栏沿相同方向过渡。
  private scrollShade(distance: number): number {
    const lo = Math.floor(this.pageOffset)
    const hi = Math.ceil(this.pageOffset)
    const a = this.motion.scrollTopOf(this.journal.pages[lo]?.record.id ?? '')
    const b = this.motion.scrollTopOf(this.journal.pages[hi]?.record.id ?? '')
    return lerp(Math.min(1, a / distance), Math.min(1, b / distance), this.pageOffset - lo)
  }

  // 横翻：基于单一 pagePos 的三页容器，手势、连翻、中途反向与退场共用同一状态源。
  private onPagePanStart(offsetX: number): void {
    if (this.pullTracking && this.pullStartX <= edgeWidth && offsetX > 0) { return }
    if (!this.alive || this.journal.pages.length <= 1 || this.motion.exiting || this.pullActive) { return }
    this.pendingLanding = undefined
    this.adjacentPages = 2
    this.gestureLock = 'swipe'
    this.pullTracking = false
    this.pageAnimActive = false
    this.pageDragStartPos = this.motion.pagePos
  }

  private onPagePanUpdate(offsetX: number): void {
    if (this.gestureLock !== 'swipe') { return }
    const maxIdx = Math.max(0, this.journal.pages.length - 1)
    const edge = clamp(this.pageDragStartPos, 0, maxIdx)
    const raw = edge + (this.pageDragStartPos - edge) / 0.32 - offsetX / this.motion.stageW
    let next = raw
    if (raw < 0) { next = raw * 0.32 }
    else if (raw > maxIdx) { next = maxIdx + (raw - maxIdx) * 0.32 }
    this.motion.pagePos = next
    this.syncPageSelection()
  }

  private onPagePanEnd(velocityX: number): void {
    if (this.gestureLock !== 'swipe') { return }
    this.gestureLock = ''
    const maxIdx = Math.max(0, this.journal.pages.length - 1)
    const base = Math.round(this.pageDragStartPos)
    let target = Math.round(this.motion.pagePos)
    if (Math.abs(velocityX) > 800) {
      target = clamp(base + (velocityX < 0 ? 1 : -1), 0, maxIdx)
    }
    target = clamp(target, 0, maxIdx)
    this.animatePageTo(target)
  }

  private animatePageTo(target: number): void {
    if (this.journal.motionReduced || (target === this.motion.pagePos && !this.pageAnimActive)) {
      this.motion.pagePos = target
      this.syncPageSelection()
      return
    }
    this.pageFrom = this.motion.pagePos
    this.pageTo = target
    this.pageStartMs = this.journal.frames.timeMs
    this.pageDurMs = Math.max(160, Math.min(360, 260 * Math.abs(target - this.pageFrom) + 120))
    this.pageAnimActive = true
    this.startClock()
  }

  private syncPageSelection(): void {
    const pages = this.journal.pages
    if (!pages.length) { return }
    const idx = clamp(Math.round(this.motion.pagePos), 0, pages.length - 1)
    if (idx !== this.positionIndex) {
      // 换场立即释放旧场次被隐藏的来源卡片与飞行封面。
      if (this.motion.flyVisible || this.journal.lifting) {
        this.finishEntry()
      }
      this.positionIndex = idx
      this.journal.selected = pages[idx].record.id
    }
  }

  @Computed
  get visibleSlots(): PageSlot[] {
    const total = this.journal.pages.length
    if (total === 0) { return [] }
    const anchor = clamp(this.positionIndex, 0, total - 1)
    const list: PageSlot[] = []
    const first = this.adjacentPages > 1 ? Math.max(0, anchor - 1) : anchor
    const last = this.adjacentPages > 0 ? Math.min(total - 1, anchor + 1) : anchor
    for (let i = first; i <= last; i++) {
      list.push({ index: i, film: this.journal.pages[i] })
    }
    return list
  }

  private detailClipShape(): RectShape | PathShape | undefined {
    const f = this.motion.frame
    if (!this.motion.ready) { return undefined }
    // 全屏且无圆角时不裁切，让投影和顶栏自由显示。
    const fullScreen = f.clipL <= 0.05 && f.clipT <= 0.05 && Math.abs(f.clipR - this.motion.stageW) <= 0.05 &&
      Math.abs(f.clipB - this.motion.stageH) <= 0.05 && f.localCornerLX < 0.05 && f.localCornerRX < 0.05
    if (fullScreen) { return undefined }
    if (f.localCornerLX === f.localCornerRX) {
      return new RectShape({ width: f.clipR - f.clipL, height: f.clipB - f.clipT,
        radiusWidth: f.localCornerLX, radiusHeight: f.localCornerLY }).offset({ x: f.clipL, y: f.clipT })
    }
    return roundedRectShape(this.getUIContext(), f.clipL, f.clipT, Math.max(f.clipL + 1, f.clipR), Math.max(f.clipT + 1, f.clipB),
      f.localCornerLX, f.localCornerLY, f.localCornerRX, f.localCornerRY)
  }

  @Builder
  topActions() {
    Column() {
      if (this.journal.pages.length > 0) {
        DetailActions({
          positionNumber: this.positionIndex + 1, total: this.journal.pages.length, journal: this.journal,
          progress: this.motion.progress, pull: this.motion.pull,
          goBack: (): void => this.requestDismiss(),
          playFrom: (): void => {
            if (!this.motion.exiting) { this.journal.play(0, this.journal.selected) }
          },
          share: (): void => {
            if (!this.motion.exiting) { this.journal.share(this.journal.selected) }
          },
          edit: (): void => {
            if (!this.motion.exiting && this.journal.pages[this.positionIndex]) {
              this.journal.edit(this.journal.pages[this.positionIndex])
            }
          }
        })
      }
    }
    .width('100%').padding(this.journal.insets.topAndSides)
    .opacity(this.motion.ready ? 1 : 0)
    .hitTestBehavior(this.motion.actionsVisible ? HitTestMode.Default : HitTestMode.None)
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.TopStart }) {
        Row().width('100%').height('100%').backgroundColor(Color.Black)
          .opacity(0.25 * this.motion.progress * (1 - this.motion.pull)).hitTestBehavior(HitTestMode.None)
        Stack({ alignContent: Alignment.TopStart }) {
          Stack({ alignContent: Alignment.TopStart }) {
            Stack({ alignContent: Alignment.TopStart }) {
              // 纸面背景层（独立 opacity，不影响飞行封面与正文显隐）
              Stack() {}
                .width(this.motion.stageW).height(this.motion.stageH)
                .backgroundColor(paper)
                .opacity(this.motion.frame.paperAlpha)
                .shadow({
                  radius: detailShadow * (1 - this.motion.frame.paperAlpha) + 12 * this.shadowStrength(),
                  offsetY: 6 * this.shadowStrength(), color: '#22000000'
                })

              // 翻页外的背景混色层（受同一圆角外框裁切）
              DetailBackdrop({ motion: this.motion, pages: this.journal.pages, pageOffset: this.pageOffset,
                shade: this.scrollShade(192) })

              // 翻页容器与背景共用纸面圆角外框。
              if (this.journal.pages.length > 0) {
                Stack({ alignContent: Alignment.TopStart }) {
                  Stack({ alignContent: Alignment.TopStart }) {
                    ForEach(this.visibleSlots, (slot: PageSlot) => {
                      DetailPageContent({ film: slot.film, journal: this.journal, motion: this.motion, wide: this.wide,
                        onScrollTop: (id: string, top: number): void => { this.motion.setScrollTop(id, top) } })
                      .width(this.motion.stageW).height(this.motion.stageH).position({ x: 0, y: 0 })
                      .translate({ x: (slot.index - this.motion.pagePos) * this.motion.stageW, y: 0 })
                    }, (slot: PageSlot): string => slot.film.record.id)
                  }
                  .id('details').width('100%').height('100%').clip(true)
                  .hitTestBehavior(this.motion.exiting ? HitTestMode.None : HitTestMode.Default)
                  .parallelGesture(PanGesture({ direction: PanDirection.Horizontal, distance: 10 })
                    .onActionStart((e: GestureEvent): void => this.onPagePanStart(e.offsetX))
                    .onActionUpdate((e: GestureEvent): void => this.onPagePanUpdate(e.offsetX))
                    .onActionEnd((e: GestureEvent): void => this.onPagePanEnd(e.velocityX))
                    .onActionCancel((): void => {
                      if (this.gestureLock === 'swipe') { this.gestureLock = ''; this.animatePageTo(this.positionIndex) }
                    }))
                }
                .width('100%').height('100%')
                .opacity(this.motion.frame.alpha)
                Row().width('100%').height(this.journal.insets.top + 76).position({ x: 0, y: 0 })
                  .linearGradient({ angle: 180, colors: [
                    [paperTint(this.getUIContext(), 'FF'), 0], [paperTint(this.getUIContext(), 'DA'), .4],
                    [paperTint(this.getUIContext(), '66'), .7], [paperTint(this.getUIContext(), '00'), 1]
                  ] }).opacity(this.scrollShade(72) * this.motion.frame.paperAlpha).hitTestBehavior(HitTestMode.None)
              }
            }
            .width(this.motion.stageW).height(this.motion.stageH)
            .clipShape(this.detailClipShape())
          }
          .width(this.motion.stageW).height(this.motion.stageH)
          .scale({ x: this.motion.frame.scaleX, y: this.motion.frame.scaleY, centerX: 0, centerY: 0 })

          // 海报按实际显示框裁切，票根与详情宽高比不同时仍保持原图比例。
          FlyingPosterView({ motion: this.motion })
        }
        .width(this.motion.stageW).height(this.motion.stageH)
        .translate({ x: this.motion.frame.tx, y: this.motion.frame.ty })
        .opacity(this.motion.ready ? 1 : 0)
        if (this.journal.detailBarVisible) {
          HomeShade({ journal: this.journal }).padding(this.journal.insets.sides)
            .opacity(1 - segment(this.motion.progress * (1 - this.motion.pull), 0.7, 1))
            .hitTestBehavior(HitTestMode.None)
        }
      }
      .width('100%').height('100%').id('detailStage')
      .hitTestBehavior(this.motion.exiting ? HitTestMode.None : HitTestMode.Default)
      .onAreaChange((oldArea: Area, area: Area): void => { this.onStageArea(area) })
    }
    .title({ builder: this.topActions, height: this.journal.insets.top + 60 }, floatingTitle)
    .hideBackButton(true).mode(NavDestinationMode.DIALOG).backgroundColor(Color.Transparent)
    .attributeModifier(new PageFocus(this.journal.openForms > 0))
    .opacity(this.popScheduled ? 0 : 1)
    .hitTestBehavior(this.motion.exiting || this.popScheduled ? HitTestMode.None : HitTestMode.Default)
    .onTouch((e: TouchEvent): void => this.trackPullTouch(e))
    .onBackPressed((): boolean => { this.requestDismiss(); return true })
    .onWillDisappear((): void => {
      this.stopClock()
      if (this.session === this.journal.detailSession) {
        this.journal.detailBarVisible = false
        this.releaseHidden()
        this.journal.pages = []
      }
    })
  }

  private shadowStrength(): number {
    const f = this.motion.frame
    return clamp(f.elevation / detailShadow, 0, 1)
  }
}
