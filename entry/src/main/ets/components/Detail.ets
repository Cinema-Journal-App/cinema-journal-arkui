import displaySync from '@ohos.graphics.displaySync'
import { PathShape } from '@kit.ArkUI'
import { common } from '@kit.AbilityKit'
import { Film } from '../model/Library'
import { Journal } from '../model/Journal'
import { FilmSection } from './FilmSection'
import { backdropIndices, CoverImage, Poster } from './Poster'
import { ArchivedTicket } from './TicketImage'
import { TicketStub } from './Ticket'
import { confirmDelete, floatingTitle, iconColor, ink, muted, paper, paperTint, themeColor, PageFocus } from './Design'
import { DetailActions } from './DetailActions'
import {
  clamp, detailEntryMillis, detailEntryPaperFrame, detailExitMillis,
  detailGestureMillis, detailPullFrame, detailPullResistance, detailPullThreshold, detailReturnDuration, detailShadow,
  DetailFrame, easeInOutCurve, entryPaperEnd, entryTextEnd, entryTextStart, gestureTextEnd,
  identityFrame, landingCurve, lerp, lerpRect, posterWindowVisible, pullCommitVelocity, pullRange, pullSlop, RectVp, resolveSourceTarget,
  roundedRectShape, segment, SourceTarget, ticketLift, ticketTearEnd
} from './TicketMotion'

export type MotionMode = 'enter' | 'open' | 'pull' | 'pullCancel' | 'pullExit' | 'exitFallback'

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
  @Trace enterTarget: number = 1 // 入场（1）或入场中途反向收回（0）的目标
  @Trace open: number = 0
  @Trace pull: number = 0
  @Trace turn: number = 1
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
    this.scrollOffsets.set(id, Math.max(0, top))
  }

  scrollTopOf(id: string): number {
    return this.scrollOffsets.get(id) ?? 0
  }

  @Computed
  get flyVisible(): boolean { return !!this.source }

  @Computed
  get sourceLocal(): RectVp {
    if (!this.source) { return this.posterLocal }
    const r = this.source.rect
    return { x: r.x - this.originWinX, y: r.y - this.originWinY, width: r.width, height: r.height }
  }

  private posterFraction(): number {
    return landingCurve(segment(this.open, this.source?.kind === 'ticket' ? ticketLift : 0, 1))
  }

  @Computed
  get flyRect(): RectVp {
    const rect = lerpRect(this.sourceLocal, this.posterLocal, this.posterFraction())
    rect.x += (this.flyPage - this.pagePos) * this.stageW
    return rect
  }

  // 纸面接近顶栏时原位淡入。整个展开过程都保留同一个返回按钮。
  @Computed
  get titleAlpha(): number {
    const edge = Math.max(this.frame.clipT, this.frame.clipL, this.stageW - this.frame.clipR)
    return this.infoAlpha() * (1 - easeInOutCurve(segment(edge, 0, 44)))
  }

  infoOffset(id: string): number {
    if (!this.posterHidden(id)) { return 0 }
    return this.wide ? Math.max(0, this.flyRect.x + this.flyRect.width - this.posterLocal.x - this.posterLocal.width) :
      Math.max(0, this.flyRect.y + this.flyRect.height - this.posterLocal.y - this.posterLocal.height)
  }

  // 展开和下拉独立叠加。按住时两个进度均冻结，回弹或反向可从同一帧开始。
  @Computed
  get frame(): DetailFrame {
    const w = this.stageW
    const h = this.stageH
    const base = this.source && this.open < 1 ?
      detailEntryPaperFrame(this.open, this.sourceLocal, this.source.leftCorner, this.source.rightCorner, w, h) : identityFrame(w, h)
    if (!this.ready) {
      base.paperAlpha = 0
      base.alpha = 0
      return base
    }
    if (this.open < 1) {
      if (this.flyVisible) {
        base.paperAlpha = this.source?.kind === 'ticket' ? segment(this.open, ticketLift * 0.4, ticketLift * 1.5) :
          segment(this.open, 0, 0.12)
      } else {
        base.ty = 36 * (1 - landingCurve(segment(this.open, 0, entryPaperEnd)))
        base.paperAlpha = segment(this.open, 0, 0.5)
        base.alpha = segment(this.open, 0.05, 0.55)
      }
    }
    if (this.pull <= 0) { return base }
    return detailPullFrame(base, this.pull, this.turn, w, h, this.originWinX, this.originWinY,
      this.flyVisible ? this.flyRect : this.posterLocal, this.mode === 'pullExit' ? this.target : undefined)
  }

  infoAlpha(): number {
    if (!this.ready) { return 0 }
    const entry = easeInOutCurve(segment(this.open, entryTextStart, entryTextEnd))
    const pull = 1 - easeInOutCurve(segment(this.pull, 0.045, gestureTextEnd))
    return entry * pull
  }

  flyCorner(left: boolean): number {
    if (!this.source) { return this.pageCorner() }
    const radius = lerp(left ? this.source.leftCorner : this.source.rightCorner, this.pageCorner(), this.posterFraction())
    if (!this.target) { return radius * this.frame.scaleX }
    const end = left ? this.target.leftCorner : this.target.rightCorner
    return lerp(radius * this.frame.scaleX, end, this.frame.landing)
  }

  flyLift(): number {
    const lift = lerp(this.source?.lift ?? 0, this.wide ? 23 : 24, this.posterFraction()) * this.frame.scaleX
    return this.target ? lerp(lift, this.target.lift, this.frame.landing) : lift
  }

  badgeAlpha(): number {
    if (this.source?.kind === 'hero') { return 0 }
    const progress = this.posterFraction() * (1 - this.frame.landing)
    return 1 - segment(progress, 0, 0.35)
  }

  // 详情页内某场次海报是否让位给飞行封面隐藏。
  posterHidden(id: string): boolean {
    return this.flyVisible && this.flyFilm?.record.id === id
  }

  // 只有命中策略真正改变时才更新 NavDestination，保留按下中的标题栏按钮。
  @Computed
  get exiting(): boolean {
    return this.mode === 'pullExit' || this.mode === 'exitFallback' || (this.mode === 'enter' && this.enterTarget < 1)
  }

  @Computed
  get actionsVisible(): boolean {
    return this.mode === 'open' || (this.mode === 'enter' && this.enterTarget >= 1) || this.mode === 'pullCancel'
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
      Column() { TicketStub({ film: this.liveFilm }) }.width('100%').margin({ top: 26 })
      ArchivedTicket({ recordId: this.liveFilm.record.id, revision: this.journal.photoRevision,
        reduced: this.journal.motionReduced })
      FilmSection({ journal: this.journal, film: this.liveFilm }).margin({ top: 18 })
      Row({ space: 7 }) {
        Image($r('app.media.remove')).width(18).height(18).colorFilter(iconColor(this.getUIContext(), $r('app.color.remove')))
        Text('删除这条记录').fontSize(15).fontColor('#D84536')
      }.height(48).margin({ top: 24 }).id('delete-' + this.liveFilm.record.id)
      .onClick((): void => confirmDelete(this.getUIContext(), this.journal, this.liveFilm))
    }.width('100%').constraintSize({ maxWidth: 520 }).alignItems(this.wide ? HorizontalAlign.Start : HorizontalAlign.Center)
    .translate({ x: this.wide ? this.motion.infoOffset(this.liveFilm.record.id) : 0,
      y: this.wide ? 0 : this.motion.infoOffset(this.liveFilm.record.id) })
    .opacity(this.motion.infoAlpha())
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
    return base * (1 - 0.75 * this.shade) * landingCurve(segment(this.motion.open, 0.12, 0.92))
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

  @Computed
  get widthVp(): number { return this.motion.flyRect.width * this.motion.frame.scaleX }

  @Computed
  get heightVp(): number { return this.motion.flyRect.height * this.motion.frame.scaleY }

  private radii(): BorderRadiuses {
    const lc = this.motion.flyCorner(true)
    const rc = this.motion.flyCorner(false)
    return { topLeft: lc, bottomLeft: lc, topRight: rc, bottomRight: rc }
  }

  build() {
    if (this.motion.flyVisible && this.motion.flyFilm) {
      Stack({ alignContent: Alignment.TopStart }) {
        Poster({ film: this.motion.flyFilm!, posterWidth: this.widthVp,
          posterHeight: this.motion.source?.kind === 'ticket' ? this.heightVp : 0,
          badgeAlpha: this.motion.badgeAlpha(), inFlight: true, corner: 0, lift: 0, pixels: 500 })
      }
      .width(this.widthVp).height(this.heightVp).borderRadius(this.radii()).clip(true)
      .position({ x: this.motion.flyRect.x * this.motion.frame.scaleX, y: this.motion.flyRect.y * this.motion.frame.scaleY })
      .shadow({ radius: this.motion.flyLift(), offsetY: this.motion.flyLift() * 0.48, color: '#38000000' })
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
  private popScheduled: boolean = false

  private vsync?: displaySync.DisplaySync
  private frameCb = (info: displaySync.IntervalInfo): void => { this.onFrame() }
  private clockRunning: boolean = false

  private enterStartMs: number = 0
  private enterFromOpen: number = 0
  private enterDurMs: number = detailEntryMillis

  private cancelStartMs: number = 0
  private cancelFromPull: number = 0
  private cancelFromOpen: number = 0
  private cancelDurMs: number = detailReturnDuration

  private exitStartMs: number = 0
  private exitFromValue: number = 0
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
  private pullLastY: number = 0
  private pullLastTime: number = 0
  private pullVelocityY: number = 0
  private pullBaseOffset: number = 0
  private pullTotalVp: number = 0
  private gestureLock: string = ''

  // 横翻手势跟踪
  private pageDragStartPos: number = 0
  private lastStageW: number = 0
  private lastStageH: number = 0
  private pendingExitTimer: number = -1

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
    clearTimeout(this.pendingExitTimer)
    this.stopClock()
    if (this.vsync) {
      try { this.vsync.off('frame', this.frameCb) } catch {}
      this.vsync = undefined
    }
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
        this.startFallbackExit(this.motion.pull)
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

  private animateOpen(target: number): void {
    this.motion.mode = 'enter'
    this.motion.enterTarget = target
    this.enterFromOpen = this.motion.open
    this.enterStartMs = Date.now()
    const duration = target === 1 ? detailEntryMillis : detailExitMillis
    this.enterDurMs = Math.max(1, Math.abs(this.enterFromOpen - target) * duration)
    this.startClock()
  }

  private startInitialEntry(): void {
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
    this.motion.open = 0
    this.animateOpen(1)
  }

  // 原卡再次点开时反向续播。切换场次时从新卡的实际位置起飞。
  @Monitor('journal.detailSession')
  onSessionChange(): void {
    if (!this.alive || this.journal.detailSession === this.session) { return }
    this.session = this.journal.detailSession
    clearTimeout(this.pendingExitTimer)
    this.popScheduled = false
    this.stopGestures()
    this.focusSelection()
    this.motion.pagePos = this.positionIndex
    if (this.motion.mode === 'enter' && this.motion.flyVisible &&
      this.motion.flyFilm?.record.id === this.journal.selected && !this.journal.motionReduced) {
      this.animateOpen(1)
      return
    }
    this.releaseHidden()
    this.motion.pull = 0
    this.motion.turn = 1
    this.motion.target = undefined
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
    this.motion.pull = 0
    this.motion.mode = 'open'
    this.motion.source = undefined
    this.motion.flyFilm = undefined
    this.motion.turn = 1
    this.motion.target = undefined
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
    this.motion.turn = 1
    this.cancelFromPull = this.motion.pull
    this.cancelFromOpen = this.motion.open
    this.cancelStartMs = Date.now()
    this.cancelDurMs = Math.max(140, detailReturnDuration * (0.5 + this.cancelFromPull) + (this.cancelFromOpen < 1 ? 60 : 0))
    this.startClock()
  }

  private startClock(): void {
    if (!this.alive || this.clockRunning) { return }
    if (!this.vsync) {
      this.vsync = displaySync.create()
      this.vsync.on('frame', this.frameCb)
    }
    this.vsync.start()
    this.clockRunning = true
  }

  private stopClock(): void {
    if (this.vsync && this.clockRunning) {
      this.vsync.stop()
      this.clockRunning = false
    }
  }

  private stopClockIfIdle(): void {
    const busyAnim = (this.motion.mode === 'enter') || this.motion.mode === 'pullCancel' || this.motion.mode === 'pullExit' ||
      this.motion.mode === 'exitFallback' || this.pageAnimActive
    if (!busyAnim) { this.stopClock() }
  }

  private onFrame(): void {
    if (!this.alive || this.session !== this.journal.detailSession) { return }
    const now = Date.now()

    // 首帧只排版当前场次。随后每帧多挂载一个相邻页，横滑可随时接管。
    if (this.adjacentPages < 2 && !this.motion.exiting) { this.adjacentPages++ }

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
      const t = clamp((now - this.enterStartMs) / this.enterDurMs, 0, 1)
      if (t < 0.5 && this.motion.enterTarget === 1) { this.updatePosterLocal() }
      this.motion.open = lerp(this.enterFromOpen, this.motion.enterTarget, t)
      if (t >= 1) {
        if (this.motion.enterTarget === 1) { this.finishEntry() } else { this.completeExit() }
        return
      }
    } else if (this.motion.mode === 'pullCancel') {
      const elapsed = now - this.cancelStartMs
      if (elapsed >= this.cancelDurMs) {
        this.finishEntry()
        return
      }
      const progress = landingCurve(elapsed / this.cancelDurMs)
      this.motion.pull = this.cancelFromPull * (1 - progress)
      this.motion.open = lerp(this.cancelFromOpen, 1, progress)
    } else if (this.motion.mode === 'pullExit' || this.motion.mode === 'exitFallback') {
      const t = clamp((now - this.exitStartMs) / this.exitDurMs, 0, 1)
      this.motion.pull = lerp(this.exitFromValue, 1, t)
      if (t >= 1) { this.completeExit() }
    }
    if (this.journal.detailOpening && this.motion.source?.kind === 'ticket') {
      // 副券撕开后留在纸面背后。提前下拉时，随海报一起归位。
      this.journal.tearProgress = this.motion.open >= entryPaperEnd ? 0 :
        easeInOutCurve(segment(this.motion.open, 0, ticketTearEnd)) * (1 - this.motion.frame.landing)
    }
    this.stopClockIfIdle()
  }

  private completeExit(): void {
    if (this.popScheduled || !this.alive || this.session !== this.journal.detailSession) { return }
    this.popScheduled = true
    this.stopClock()
    this.releaseHidden()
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
    if (this.motion.mode === 'enter') {
      this.animateOpen(0)
      return
    }
    this.prepareExitLanding(this.motion.mode === 'pull' || this.motion.mode === 'pullCancel')
  }

  // 下拉已露出底页，只能使用眼前的落点。点按返回可在纸面遮挡期间预先露出相邻卡。
  private prepareExitLanding(fromPull: boolean): void {
    clearTimeout(this.pendingExitTimer)
    const film = this.currentFilm()
    if (!film) {
      this.startFallbackExit(this.motion.pull)
      return
    }
    const id = film.record.id
    const target = this.measureSource(id)
    const prefix = this.journal.origin
    const fromList = prefix === 'wall-' || prefix === 'found-' || prefix === 'visits-' || prefix === 'venue-'
    if (target || fromPull || !fromList || !this.journal.revealSource(this.journal.originPage, id)) {
      this.finishExitLanding(target, fromPull)
      return
    }

    // 虚拟行可能晚于滚动请求挂载。测量完成后固定落点，交接期间不再移动列表。
    const session = this.session
    const measure = (attempt: number): void => {
      this.pendingExitTimer = setTimeout((): void => {
        if (!this.alive || this.popScheduled || this.session !== session || this.motion.exiting) { return }
        const selected = this.journal.selected
        const landing = this.measureSource(selected)
        if (landing || selected !== id || attempt >= 6) {
          this.finishExitLanding(landing, false)
        } else {
          measure(attempt + 1)
        }
      }, attempt === 0 ? 48 : 32)
    }
    measure(0)
  }

  private finishExitLanding(target: SourceTarget | undefined, fromPull: boolean): void {
    clearTimeout(this.pendingExitTimer)
    if (!this.alive || this.popScheduled) { return }
    const film = this.currentFilm()
    if (!target || !film) {
      this.startFallbackExit(this.motion.pull)
      return
    }
    if (!this.motion.flyVisible) {
      const poster = this.measureDetailPosterLocal()
      const safe = this.journal.insets
      if (!posterWindowVisible(poster, this.motion.stageW, this.motion.stageH, safe.top, safe.bottom)) {
        this.startFallbackExit(this.motion.pull)
        return
      }
      this.motion.posterLocal = poster
      this.motion.flyFilm = film
      this.motion.flyPage = this.motion.pagePos
      this.motion.source = target
    }
    this.hideSource(this.journal.origin + film.record.id)
    if (!fromPull) {
      this.animateOpen(0)
      return
    }
    this.motion.target = target
    this.motion.mode = 'pullExit'
    this.motion.turn = this.motion.pull
    this.exitFromValue = this.motion.pull
    this.exitStartMs = Date.now()
    this.exitDurMs = Math.max(110, (1 - this.exitFromValue) * detailGestureMillis)
    this.startClock()
  }

  private startFallbackExit(fromPull: number): void {
    clearTimeout(this.pendingExitTimer)
    this.motion.target = undefined
    this.motion.mode = 'exitFallback'
    this.motion.source = undefined
    this.releaseHidden()
    this.motion.pull = fromPull
    this.motion.turn = Math.min(0.99, fromPull)
    this.exitFromValue = fromPull
    this.exitStartMs = Date.now()
    this.exitDurMs = Math.max(120, (1 - fromPull) * detailExitMillis)
    this.startClock()
  }

  // 顶部下拉跟踪：与内部纵向滚动和横翻通过方向判定及 gestureLock 互斥。
  private trackPullTouch(event: TouchEvent): void {
    const finger = event.changedTouches[0]
    if (!finger || !this.alive || this.journal.pages.length === 0) { return }
    if (this.motion.exiting) { return }
    const now = Date.now()

    if (event.type === TouchType.Down) {
      if (this.gestureLock === 'swipe') { return }
      // 仅当正文处于顶部（含正在展开中的首屏）才允许下拉。
      const scroller = this.currentScrollerOffset()
      if (scroller > 1) { return }
      this.pullTracking = true
      this.pullActive = false
      this.pullStartX = finger.windowX
      this.pullStartY = finger.windowY
      this.pullLastY = finger.windowY
      this.pullLastTime = now
      this.pullVelocityY = 0
      return
    }
    if (!this.pullTracking) { return }
    const released = event.type === TouchType.Up
    // 快速下滑的最后一段位移可能只出现在抬手事件里。
    if (event.type === TouchType.Move || (released && finger.windowY !== this.pullLastY)) {
      const dy = finger.windowY - this.pullStartY
      const dx = finger.windowX - this.pullStartX
      if (!this.pullActive) {
        if (this.gestureLock === 'swipe') { this.pullTracking = false; return }
        if (dy > pullSlop && dy > Math.abs(dx) * 1.25) {
          clearTimeout(this.pendingExitTimer)
          this.pullActive = true
          this.gestureLock = 'pull'
          this.pageAnimActive = false
          // 在手势接管这一帧反解阻尼曲线，回弹中重抓不会丢掉已拉出的距离。
          this.pullBaseOffset = detailPullResistance * this.motion.pull / (pullRange - this.motion.pull)
          this.motion.mode = 'pull'
          this.motion.turn = 1
          this.stopClock()
        } else {
          if (released || dy < -pullSlop || (Math.abs(dx) > dy * 1.3 && Math.abs(dx) > pullSlop)) {
            this.pullTracking = false
          }
          return
        }
      }
      const vy = (finger.windowY - this.pullLastY) / Math.max(1, now - this.pullLastTime) * 1000
      this.pullVelocityY = this.pullVelocityY * 0.4 + vy * 0.6
      this.pullLastY = finger.windowY
      this.pullLastTime = now
      this.pullTotalVp = Math.max(0, this.pullBaseOffset + dy)
      if (!this.journal.motionReduced) {
        this.motion.pull = pullRange * this.pullTotalVp / (this.pullTotalVp + detailPullResistance)
      }
      if (!released) { return }
    }
    // Up / Cancel
    this.pullTracking = false
    if (!this.pullActive) { return }
    this.pullActive = false
    this.gestureLock = ''
    const flick = now - this.pullLastTime < 100 && this.pullVelocityY > pullCommitVelocity
    const commit = released && (this.pullTotalVp > detailPullThreshold || (this.pullTotalVp > pullSlop * 1.5 && flick))
    if (commit) {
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
  private onPagePanStart(): void {
    if (!this.alive || this.journal.pages.length <= 1 || this.motion.exiting || this.pullActive) { return }
    clearTimeout(this.pendingExitTimer)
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
    this.pageStartMs = Date.now()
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

  private visibleSlots(): PageSlot[] {
    const total = this.journal.pages.length
    if (total === 0) { return [] }
    const anchor = clamp(Math.round(this.motion.pagePos), 0, total - 1)
    const list: PageSlot[] = []
    const first = this.adjacentPages > 1 ? Math.max(0, anchor - 1) : anchor
    const last = this.adjacentPages > 0 ? Math.min(total - 1, anchor + 1) : anchor
    for (let i = first; i <= last; i++) {
      list.push({ index: i, film: this.journal.pages[i] })
    }
    return list
  }

  private detailClipShape(): PathShape | undefined {
    const f = this.motion.frame
    if (!this.motion.ready) { return undefined }
    // 全屏且无圆角时不裁切，让投影和顶栏自由显示。
    const fullScreen = f.clipL <= 0.05 && f.clipT <= 0.05 && Math.abs(f.clipR - this.motion.stageW) <= 0.05 &&
      Math.abs(f.clipB - this.motion.stageH) <= 0.05 && f.localCornerLX < 0.05 && f.localCornerRX < 0.05
    if (fullScreen) { return undefined }
    return roundedRectShape(this.getUIContext(), f.clipL, f.clipT, Math.max(f.clipL + 1, f.clipR), Math.max(f.clipT + 1, f.clipB),
      f.localCornerLX, f.localCornerLY, f.localCornerRX, f.localCornerRY)
  }

  @Builder
  topActions() {
    Column() {
      if (this.journal.pages.length > 0) {
        DetailActions({
          positionNumber: this.positionIndex + 1, total: this.journal.pages.length, reduced: this.journal.motionReduced,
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
    .scale({ x: this.motion.frame.scaleX, y: this.motion.frame.scaleY, centerX: 0, centerY: 0 })
    .translate({ x: this.motion.frame.tx, y: this.motion.pull > 0 ? this.motion.frame.ty : 0 })
    .opacity(this.motion.titleAlpha)
    .hitTestBehavior(this.motion.actionsVisible ? HitTestMode.Default : HitTestMode.None)
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.TopStart }) {
        // 外层平移 + 中间层以左上角为锚点缩放：局部点 p 的窗口位置为 O_win + (p.x * sx + tx, p.y * sy + ty)。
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

              // 翻页容器与顶栏共用纸面圆角外框裁切与透明度
              if (this.journal.pages.length > 0) {
                Stack({ alignContent: Alignment.TopStart }) {
                  Stack({ alignContent: Alignment.TopStart }) {
                    ForEach(this.visibleSlots(), (slot: PageSlot) => {
                      DetailPageContent({ film: slot.film, journal: this.journal, motion: this.motion, wide: this.wide,
                        onScrollTop: (id: string, top: number): void => { this.motion.setScrollTop(id, top) } })
                      .width(this.motion.stageW).height(this.motion.stageH).position({ x: 0, y: 0 })
                      .translate({ x: (slot.index - this.motion.pagePos) * this.motion.stageW, y: 0 })
                    }, (slot: PageSlot): string => slot.film.record.id)
                  }
                  .id('details').width('100%').height('100%').clip(true)
                  .hitTestBehavior(this.motion.exiting ? HitTestMode.None : HitTestMode.Default)
                  .parallelGesture(PanGesture({ direction: PanDirection.Horizontal, distance: 10 })
                    .onActionStart((): void => this.onPagePanStart())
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
      }
      .width('100%').height('100%').id('detailStage')
      .hitTestBehavior(this.motion.exiting ? HitTestMode.None : HitTestMode.Default)
      .onAreaChange((oldArea: Area, area: Area): void => { this.onStageArea(area) })
    }
    .title({ builder: this.topActions, height: this.journal.insets.top + 60 }, floatingTitle)
    .hideBackButton(true).mode(NavDestinationMode.DIALOG).backgroundColor(Color.Transparent)
    .attributeModifier(new PageFocus(this.journal.openForms > 0))
    .hitTestBehavior(this.motion.exiting ? HitTestMode.None : HitTestMode.Default)
    .onTouch((e: TouchEvent): void => this.trackPullTouch(e))
    .onBackPressed((): boolean => { this.requestDismiss(); return true })
    .onWillDisappear((): void => {
      clearTimeout(this.pendingExitTimer)
      this.stopClock()
      if (this.session === this.journal.detailSession) {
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
