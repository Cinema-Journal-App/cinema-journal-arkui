import displaySync from '@ohos.graphics.displaySync'
import { PathShape } from '@kit.ArkUI'
import { common } from '@kit.AbilityKit'
import { Film } from '../model/Library'
import { Journal } from '../model/Journal'
import { FilmSection } from './FilmSection'
import { CoverImage, Poster } from './Poster'
import { ArchivedTicket } from './TicketImage'
import { TicketStub } from './Ticket'
import { confirmDelete, floatingTitle, iconColor, ink, muted, paper, paperTint, themeColor } from './Design'
import { DetailActions } from './DetailActions'
import {
  clamp, clickLanding, clickPaperEnd, detailCornerStart, detailEntryMillis, detailEntryPaperFrame, detailExitMillis,
  detailGestureMillis, detailPullFrame, detailPullResistance, detailPullThreshold, detailReturnDuration, detailShadow,
  DetailFrame, easeInOutCurve, entryTextEnd, entryTextStart, gestureTextEnd,
  identityFrame, landingCurve, lerp, lerpRect, pullCommitVelocity, pullRange, pullSlop, RectVp, resolveSourceTarget,
  roundedRectShape, segment, SourceTarget, textExitEnd, ticketLift, ticketTearEnd
} from './TicketMotion'

export type MotionMode = 'enter' | 'open' | 'pull' | 'pullCancel' | 'pullExit' | 'exitClick' | 'exitFallback'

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
  @Trace reopening: boolean = false
  @Trace open: number = 0
  @Trace pull: number = 0
  @Trace turn: number = 1
  @Trace clickExit: number = 0
  @Trace pagePos: number = 0
  @Trace wide: boolean = false
  @Trace stageW: number = 365
  @Trace stageH: number = 800
  @Trace originWinX: number = 0
  @Trace originWinY: number = 0

  @Trace posterLocal: RectVp = { x: 77, y: 110, width: 210, height: 315 }
  @Trace sourceLocal: RectVp = { x: 16, y: 180, width: 110, height: 165 }
  @Trace sourceLC: number = 10
  @Trace sourceRC: number = 10
  @Trace isTicketSource: boolean = false
  @Trace target?: SourceTarget = undefined

  @Trace flyFilm?: Film = undefined
  @Trace flyVisible: boolean = false
  @Trace clickFlyStart: RectVp = { x: 77, y: 110, width: 210, height: 315 }
  @Trace baseClipLocal: RectVp = { x: 0, y: 0, width: 365, height: 800 }
  @Trace baseCornerLC: number = 28
  @Trace baseCornerRC: number = 28
  @Trace cancelT: number = 1
  private cancelClipFrom: RectVp = { x: 0, y: 0, width: 365, height: 800 }
  private cancelPaperFrom: number = 1
  private cancelCornerLC: number = 28
  private cancelCornerRC: number = 28
  @Trace shadeTick: number = 0
  private shadeMap: Map<number, number> = new Map<number, number>()

  pageCorner(): number { return this.wide ? 15 : 13 }

  setScrollTop(index: number, top: number): void {
    this.shadeMap.set(index, Math.max(0, top))
    this.shadeTick++
  }

  scrollTopOf(index: number): number {
    return this.shadeMap.get(index) ?? 0
  }

  shadeFor(index: number): number {
    const v = this.shadeMap.get(index) ?? 0
    this.shadeTick // 订阅滚动变化，供背景混色刷新
    return clamp(v / 192, 0, 1)
  }

  beginPullSnapshot(): void {
    this.baseClipLocal = { x: this.frame().clipL, y: this.frame().clipT,
      width: Math.max(1, this.frame().clipR - this.frame().clipL), height: Math.max(1, this.frame().clipB - this.frame().clipT) }
    this.baseCornerLC = this.frame().localCornerLX
    this.baseCornerRC = this.frame().localCornerRX
  }

  beginCancelSnapshot(): void {
    this.cancelClipFrom = { x: this.baseClipLocal.x, y: this.baseClipLocal.y,
      width: this.baseClipLocal.width, height: this.baseClipLocal.height }
    this.cancelCornerLC = this.baseCornerLC
    this.cancelCornerRC = this.baseCornerRC
    this.cancelPaperFrom = Math.max(0.55, this.paperOpacity())
    this.cancelT = 0
  }

  setCancelProgress(progress: number): void {
    this.cancelT = clamp(progress, 0, 1)
  }

  posterFraction(): number {
    const delay = this.reopening ? 0 : (this.isTicketSource ? ticketLift : 0)
    return landingCurve(segment(this.open, delay, 1))
  }

  // 飞行封面在内层局部坐标系下的矩形。
  flyEntryLocal(): RectVp {
    return lerpRect(this.sourceLocal, this.posterLocal, this.posterFraction())
  }

  targetLocal(): RectVp | undefined {
    const t = this.target
    if (!t) { return undefined }
    return {
      x: t.rect.x - this.originWinX, y: t.rect.y - this.originWinY,
      width: t.rect.width, height: t.rect.height
    }
  }

  private localRectFromEdges(l: number, t: number, r: number, b: number): RectVp {
    return { x: l, y: t, width: Math.max(1, r - l), height: Math.max(1, b - t) }
  }

  frame(): DetailFrame {
    const w = this.stageW
    const h = this.stageH
    if (!this.ready) {
      const f = identityFrame(w, h)
      f.paperAlpha = 0
      f.alpha = 0
      return f
    }
    if (this.mode === 'pull' || this.mode === 'pullCancel' || this.mode === 'pullExit' || this.mode === 'exitFallback') {
      const local = (this.mode !== 'exitFallback' && this.flyVisible) ? this.flyEntryLocal() : this.posterLocal
      const frame = detailPullFrame(this.pull, this.turn, w, h, this.originWinX, this.originWinY, local,
        this.mode === 'pullExit' ? this.target : undefined)
      const fullRect: RectVp = { x: 0, y: 0, width: w, height: h }
      const cornersStartL = detailCornerStart
      if (this.mode === 'pull') {
        const rect = this.localRectFromEdges(this.baseClipLocal.x, this.baseClipLocal.y,
          this.baseClipLocal.x + this.baseClipLocal.width, this.baseClipLocal.y + this.baseClipLocal.height)
        frame.clipL = rect.x; frame.clipT = rect.y
        frame.clipR = rect.x + rect.width; frame.clipB = rect.y + rect.height
        const intro = clamp(this.pull * 5, 0, 1)
        frame.localCornerLX = lerp(this.baseCornerLC, detailCornerStart, intro) / frame.scaleX
        frame.localCornerLY = frame.localCornerLX
        frame.localCornerRX = lerp(this.baseCornerRC, detailCornerStart, intro) / frame.scaleX
        frame.localCornerRY = frame.localCornerRX
        frame.paperAlpha = 1
      } else if (this.mode === 'pullCancel') {
        const t = this.cancelT
        const c = lerpRect(this.cancelClipFrom, fullRect, t)
        frame.clipL = c.x; frame.clipT = c.y
        frame.clipR = c.x + c.width; frame.clipB = c.y + c.height
        frame.localCornerLX = lerp(this.cancelCornerLC, 0, t) / frame.scaleX
        frame.localCornerLY = frame.localCornerLX
        frame.localCornerRX = lerp(this.cancelCornerRC, 0, t) / frame.scaleX
        frame.localCornerRY = frame.localCornerRX
        frame.paperAlpha = lerp(this.cancelPaperFrom, 1, t)
      } else if (this.mode === 'pullExit' && this.target) {
        const c = lerpRect(this.baseClipLocal, local, frame.landing)
        frame.clipL = c.x; frame.clipT = c.y
        frame.clipR = c.x + c.width; frame.clipB = c.y + c.height
        const visualL = lerp(cornersStartL * clamp(this.pull * 5, 0, 1), this.target.leftCorner, frame.landing)
        const visualR = lerp(cornersStartL * clamp(this.pull * 5, 0, 1), this.target.rightCorner, frame.landing)
        frame.localCornerLX = visualL / frame.scaleX
        frame.localCornerLY = visualL / frame.scaleY
        frame.localCornerRX = visualR / frame.scaleX
        frame.localCornerRY = visualR / frame.scaleY
      }
      return frame
    }
    if (this.mode === 'exitClick') {
      const base = identityFrame(w, h)
      base.paperAlpha = 1 - landingCurve(segment(this.clickExit, textExitEnd, clickPaperEnd))
      base.landing = segment(this.clickExit, 0, clickLanding)
      return base
    }
    if (this.mode === 'enter') {
      if (this.reopening || !this.hasSourceFrame()) {
        const base = identityFrame(w, h)
        const e = landingCurve(segment(this.open, 0, 0.85))
        base.paperAlpha = this.reopening ? 1 : clamp(segment(this.open, 0, 0.5), 0, 1)
        if (!this.reopening && !this.hasSourceFrame()) {
          // 无来源落点入场：短距离上移展开并淡入。
          base.ty = 36 * (1 - e)
          base.scaleX = 0.985 + 0.015 * e
          base.scaleY = base.scaleX
          base.localCornerLX = detailCornerStart * (1 - e) / base.scaleX
          base.localCornerLY = base.localCornerLX
          base.localCornerRX = base.localCornerLX
          base.localCornerRY = base.localCornerLX
        }
        return base
      }
      const paperFrame = detailEntryPaperFrame(this.open, this.sourceLocal, this.sourceLC, this.sourceRC, w, h)
      if (this.isTicketSource) {
        paperFrame.paperAlpha = segment(this.open, ticketLift * 0.4, ticketLift * 1.5)
      } else {
        paperFrame.paperAlpha = segment(this.open, 0, 0.12)
      }
      return paperFrame
    }
    return identityFrame(w, h)
  }

  private hasSourceFrame(): boolean {
    return this.sourceLocal.width > 0 && this.sourceLocal.height > 0 && this.sourceLocal.width < this.stageW - 2
  }

  paperOpacity(): number {
    return this.frame().paperAlpha
  }

  contentAlpha(): number {
    if (!this.ready) { return 0 }
    if (this.mode === 'exitFallback') { return this.frame().alpha }
    if (this.mode === 'enter' && !this.reopening && !this.hasSourceFrame()) {
      return segment(this.open, 0.05, 0.55)
    }
    return 1
  }

  // 正文文字、票根与顶栏、页码共用的显隐进度，保证任何时刻文字不与海报叠影。
  infoAlpha(): number {
    if (!this.ready) { return 0 }
    if (this.mode === 'enter' && !this.reopening && !this.hasSourceFrame()) {
      return easeInOutCurve(segment(this.open, 0.2, 0.85))
    }
    const entryVis = this.open >= 1 ? 1 : easeInOutCurve(segment(this.open, entryTextStart, entryTextEnd))
    const pullVis = 1 - easeInOutCurve(segment(this.pull, 0.045, gestureTextEnd))
    let exitVis = 1
    if (this.mode === 'exitClick') { exitVis = 1 - easeInOutCurve(segment(this.clickExit, 0, textExitEnd)) }
    if (this.mode === 'exitFallback') { exitVis = this.frame().alpha }
    return clamp(entryVis * pullVis * exitVis, 0, 1)
  }

  backdropAlpha(): number {
    if (!this.ready) { return 0 }
    if (this.mode === 'enter') {
      if (this.reopening) { return 1 }
      return landingCurve(segment(this.open, 0.12, 0.92))
    }
    return this.paperOpacity()
  }

  backdropScale(): number { return this.frame().scaleX }

  // 飞行封面的局部绘制矩形（内层局部坐标）。
  flyRect(): RectVp {
    if (this.mode === 'exitClick') {
      const to = this.targetLocal()
      if (!to) { return this.clickFlyStart }
      const t = landingCurve(segment(this.clickExit, 0, clickLanding))
      return lerpRect(this.clickFlyStart, to, t)
    }
    return this.flyEntryLocal()
  }

  flyLeftCorner(): number {
    const t = this.flyProgress()
    return lerp(this.flyStartLC, this.target && this.mode === 'exitClick' ? this.target.leftCorner : this.pageCorner(), t)
  }

  flyRightCorner(): number {
    const t = this.flyProgress()
    return lerp(this.flyStartRC, this.target && this.mode === 'exitClick' ? this.target.rightCorner : this.pageCorner(), t)
  }

  @Trace flyStartLC: number = 10
  @Trace flyStartRC: number = 10

  private flyProgress(): number {
    if (this.mode === 'exitClick') { return landingCurve(segment(this.clickExit, 0, clickLanding)) }
    return this.posterFraction()
  }

  shadowLiftFactor(): number {
    if (this.mode === 'exitClick') { return 0.35 + 0.65 * (1 - this.flyProgress()) }
    return 0.45 + 0.55 * (1 - this.posterFraction())
  }

  // 详情页内某场次海报是否让位给飞行封面隐藏。
  posterHidden(id: string): boolean {
    return this.flyVisible && this.flyFilm?.record.id === id
  }

  isExiting(): boolean {
    return this.mode === 'exitClick' || this.mode === 'pullExit' || this.mode === 'exitFallback' ||
      (this.mode === 'enter' && this.enterTarget < 1)
  }

  // 退场后段让点击穿透到底页，落下后（甚至尚未移除详情时）即可立即点下一场。
  passThrough(): boolean {
    return this.isExiting()
  }

  landingValue(): number {
    if (this.turn >= 0.999) { return 0 }
    return segment(this.pull, this.turn, 1)
  }

  contentGone(): boolean {
    if (this.mode === 'exitClick') { return this.clickExit >= textExitEnd }
    if (this.mode === 'exitFallback') { return this.pull >= 0.92 }
    if (this.mode === 'enter' && this.enterTarget < 1 && this.flyVisible) { return true }
    return false
  }

  actionsVisible(): boolean {
    return this.mode === 'open' || (this.mode === 'enter' && this.enterTarget >= 1) || this.mode === 'pullCancel'
  }
}

@ComponentV2
struct DetailPageContent {
  @Require @Param film: Film
  @Require @Param journal: Journal
  @Require @Param motion: DetailMotion
  @Require @Param pageIndex: number
  @Param wide: boolean = false
  @Event onScrollTop: (index: number, top: number) => void = (): void => {}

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
      ArchivedTicket({ recordId: this.liveFilm.record.id, revision: this.journal.photoRevision })
      FilmSection({ journal: this.journal, film: this.liveFilm }).margin({ top: 18 })
      Row({ space: 7 }) {
        Image($r('app.media.remove')).width(18).height(18).colorFilter(iconColor(this.getUIContext(), $r('app.color.remove')))
        Text('删除这条记录').fontSize(15).fontColor('#D84536')
      }.height(48).margin({ top: 24 }).id('delete-' + this.liveFilm.record.id)
      .onClick((): void => confirmDelete(this.getUIContext(), this.journal, this.liveFilm))
    }.width('100%').constraintSize({ maxWidth: 520 }).alignItems(this.wide ? HorizontalAlign.Start : HorizontalAlign.Center)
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
    .edgeEffect(EdgeEffect.None)
    .hitTestBehavior(this.motion.passThrough() ? HitTestMode.None : HitTestMode.Default)
    .onDidScroll((): void => {
      this.onScrollTop(this.pageIndex, this.scroller.currentOffset()?.yOffset ?? 0)
    })
  }
}

// 翻页容器外的公共背景：按相邻两页实际偏移混色，中途反向时随 pagePos 原路回退。
@ComponentV2
struct DetailBackdrop {
  @Require @Param journal: Journal
  @Require @Param motion: DetailMotion
  @Require @Param pages: Film[]

  @Builder
  pageLayer(index: number, layerAlpha: number) {
    if (this.pages[index]) {
      Stack() {
        if (this.pages[index].poster?.poster) {
          CoverImage({ path: this.pages[index].poster?.poster ?? '', pixels: 500, backdrop: true })
            .scale({ x: 1.2, y: 1.2 }).blur(this.getUIContext().vp2px(54))
        }
      }.width('100%').height(560).position({ x: 0, y: 0 }).clip(true)
      .linearGradient({ angle: 180, colors: [[this.pages[index].topColor, 0], [this.pages[index].bottomColor, 1]] })
      .opacity(this.weakAlpha() * layerAlpha)
      .hitTestBehavior(HitTestMode.None)
    }
  }

  private weakAlpha(): number {
    return 1
  }

  private backdropColorOpacity(): number {
    const base = (themeColor(this.getUIContext(), ink) & 255) > 128 ? 0.7 : 0.5
    return base * (1 - 0.75 * this.mixShade())
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      // 纸色打底，避免两页交叉淡化时透出底页内容。
      Row().width('100%').height(560).backgroundColor(paper).hitTestBehavior(HitTestMode.None)
      if (this.pages.length > 0) {
        Stack({ alignContent: Alignment.TopStart }) {
          this.pageLayer(this.loIndex(), 1)
          if (this.hiFrac() > 0.001 && this.hiIndex() !== this.loIndex()) {
            this.pageLayer(this.hiIndex(), this.hiFrac())
          }
        }.width('100%').height(560).position({ x: 0, y: 0 })
        .opacity(this.backdropColorOpacity())
        .hitTestBehavior(HitTestMode.None)

        Row().width('100%').height(560).position({ x: 0, y: 0 })
          .linearGradient({ angle: 180, colors: [
            [paperTint(this.getUIContext(), '85'), 0], [paperTint(this.getUIContext(), '00'), .16],
            [paperTint(this.getUIContext(), '4D'), .55], [paperTint(this.getUIContext(), 'FF'), 1]
          ] }).hitTestBehavior(HitTestMode.None)
        Row().width('100%').height(this.journal.insets.top + 76).position({ x: 0, y: 0 })
          .linearGradient({ angle: 180, colors: [
            [paperTint(this.getUIContext(), 'FF'), 0], [paperTint(this.getUIContext(), 'F5'), .58],
            [paperTint(this.getUIContext(), '00'), 1]
          ] }).opacity(this.mixShade()).hitTestBehavior(HitTestMode.None)
      }
    }.width('100%').height(560).clip(true).opacity(this.motion.backdropAlpha()).hitTestBehavior(HitTestMode.None)
  }

  private pos(): number { return clamp(this.motion.pagePos, 0, Math.max(0, this.pages.length - 1)) }
  private loIndex(): number { return clamp(Math.floor(this.pos()), 0, Math.max(0, this.pages.length - 1)) }
  private hiIndex(): number { return clamp(Math.ceil(this.pos()), 0, Math.max(0, this.pages.length - 1)) }
  private hiFrac(): number {
    if (this.hiIndex() === this.loIndex()) { return 0 }
    return clamp(this.pos() - this.loIndex(), 0, 1)
  }
  private mixShade(): number {
    const lo = this.motion.shadeFor(this.loIndex())
    if (this.hiFrac() <= 0) { return lo }
    const hi = this.motion.shadeFor(this.hiIndex())
    return lerp(lo, hi, this.hiFrac())
  }
}

@ComponentV2
struct FlyingPosterView {
  @Require @Param motion: DetailMotion

  private flyW(): number { return Math.max(1, this.motion.flyRect().width) }
  private flyH(): number { return Math.max(1, this.motion.flyRect().height) }
  private sx(): number { return this.flyW() / Math.max(1, this.motion.posterLocal.width) }
  private sy(): number { return this.flyH() / Math.max(1, this.motion.posterLocal.height) }
  private radii(): BorderRadiuses {
    const lc = this.motion.flyLeftCorner()
    const rc = this.motion.flyRightCorner()
    return { topLeft: lc, bottomLeft: lc, topRight: rc, bottomRight: rc }
  }

  build() {
    if (this.motion.flyVisible && this.motion.flyFilm) {
      Stack({ alignContent: Alignment.TopStart }) {
        Stack({ alignContent: Alignment.TopStart }) {
          Poster({ film: this.motion.flyFilm!, posterWidth: this.motion.posterLocal.width,
            posterHeight: this.motion.posterLocal.height, corner: 0, lift: 0, pixels: 500 })
            .scale({ x: this.sx(), y: this.sy(), centerX: 0, centerY: 0 })
        }
        .width(this.flyW()).height(this.flyH())
        .borderRadius(this.radii()).clip(true)
      }
      .width(this.flyW()).height(this.flyH())
      .borderRadius(this.radii())
      .position({ x: this.motion.flyRect().x, y: this.motion.flyRect().y })
      .shadow({ radius: 14 * this.motion.shadowLiftFactor(), offsetY: 7 * this.motion.shadowLiftFactor(), color: '#33000000' })
      .hitTestBehavior(HitTestMode.None).accessibilityLevel('no-hide-descendants').id('detailFlyingPoster')
    }
  }
}

@ComponentV2
export struct Detail {
  @Require @Param journal: Journal
  @Local motion: DetailMotion = new DetailMotion()
  @Local positionIndex: number = 0
  @Local wide: boolean = false

  private started: boolean = false
  private alive: boolean = false
  private session: number = 0
  private popScheduled: boolean = false
  private sourceRestored: boolean = true

  private vsync?: displaySync.DisplaySync
  private frameCb = (info: displaySync.IntervalInfo): void => { this.onFrame() }
  private lastTickMs: number = 0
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
    this.journal.tearing = ''
    this.journal.tearProgress = 0
  }

  aboutToDisappear(): void {
    this.alive = false
    this.journal.detailOpening = false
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
    this.journal.tearing = ''
    this.journal.tearProgress = 0
    this.sourceRestored = true
  }

  private restoreSource(): void {
    if (this.sourceRestored) { return }
    this.journal.lifting = ''
    this.journal.tearing = ''
    this.journal.tearProgress = 0
    this.sourceRestored = true
  }

  private hideSource(marker: string): void {
    this.journal.lifting = marker
    this.sourceRestored = false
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
    const idx = this.journal.pages.findIndex((f: Film): boolean => f.record.id === this.journal.selected)
    this.positionIndex = idx >= 0 ? idx : 0
  }

  private currentFilm(): Film | undefined {
    return this.journal.pages[this.positionIndex] ?? this.journal.byId.get(this.journal.selected)
  }

  private currentMarker(): string {
    const film = this.currentFilm()
    return film && this.journal.origin ? this.journal.origin + film.record.id : ''
  }

  private measureSource(id: string): SourceTarget | undefined {
    const ui = this.getUIContext()
    return resolveSourceTarget(ui, this.journal.origin, this.journal.originPage, id, this.journal.tickets,
      this.journal.insets, { x: this.motion.originWinX, y: this.motion.originWinY, width: this.motion.stageW, height: this.motion.stageH },
      this.windowWidthVp(), this.windowHeightVp())
  }

  private measureDetailPosterLocal(): RectVp {
    const film = this.currentFilm()
    const ui = this.getUIContext()
    if (film) {
      const node = ui.getFrameNodeById('detailPoster-' + film.record.id)
      if (node && node.isAttached()) {
        const size = node.getMeasuredSize()
        const pos = node.getPositionToWindowWithTransform()
        const f = this.motion.frame()
        const sx = Math.max(0.01, f.scaleX)
        const sy = Math.max(0.01, f.scaleY)
        // getMeasuredSize() 返回未变换布局尺寸（px），不随 scale 改变。
        const w = ui.px2vp(size.width)
        const h = ui.px2vp(size.height)
        const pageShiftX = (this.positionIndex - this.motion.pagePos) * this.motion.stageW
        const x = (pos.x - this.motion.originWinX - f.tx - pageShiftX) / sx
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
      return { x: rowLeft + ins.left + 32, y: ins.top + 72, width: 320, height: 480 }
    }
    return { x: (w + ins.left - ins.right - 210) / 2, y: ins.top + 72, width: 210, height: 315 }
  }

  private updatePosterLocal(): void {
    // 仅在页面未做下拉/收束缩放时采样静止布局位置，避免把变换结果反复当布局结果。
    const f = this.motion.frame()
    const untransformed = Math.abs(f.scaleX - 1) < 0.001 && Math.abs(f.tx) < 0.5 && Math.abs(f.ty) < 0.5
    if (untransformed && (this.motion.mode === 'open' || (this.motion.mode === 'enter' && !this.motion.reopening))) {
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
      // 窗口尺寸改变使固定坐标失效：重测当前场次落点，正在收束中的改用短距离整页退出。
      if (this.motion.mode === 'pullExit' || this.motion.mode === 'exitClick' || this.motion.mode === 'exitFallback') {
        this.motion.target = undefined
        this.motion.mode = 'exitFallback'
        this.exitFromValue = this.motion.pull
        this.exitStartMs = Date.now()
        this.exitDurMs = Math.max(120, (1 - this.exitFromValue) * detailExitMillis)
        this.startClock()
      } else {
        // 非退场态下窗口尺寸剧变（旋转/分屏/宽屏切换）：落到当前场次完整展开稳定帧并释放隐藏来源，控件立即可触达。
        this.finishEntry()
      }
    }
  }

  // 首次入场：记住来源页与前缀，记录来源海报位置，票根撕开只占开头一段。
  private startInitialEntry(): void {
    if (this.started) { return }
    this.started = true
    const film = this.currentFilm()
    if (!film) {
      this.motion.open = 1
      this.motion.mode = 'open'
      return
    }
    this.motion.flyFilm = film
    const src = this.measureSource(film.record.id)
    if (this.journal.motionReduced) {
      this.motion.open = 1
      this.motion.mode = 'open'
      this.motion.flyVisible = false
      this.releaseHidden()
      return
    }
    if (src) {
      this.motion.sourceLocal = {
        x: src.rect.x - this.motion.originWinX, y: src.rect.y - this.motion.originWinY,
        width: src.rect.width, height: src.rect.height
      }
      this.motion.sourceLC = src.leftCorner
      this.motion.sourceRC = src.rightCorner
      this.motion.isTicketSource = src.isTicket
      this.motion.flyStartLC = src.leftCorner
      this.motion.flyStartRC = src.rightCorner
      this.motion.reopening = false
      this.motion.flyVisible = true
      this.hideSource(this.journal.origin + film.record.id)
      if (src.isTicket) {
        this.journal.tearing = this.journal.origin + film.record.id
      }
    } else {
      // 没有可测来源落点：全屏短距离展开淡入，不伪造来源飞行。
      this.motion.sourceLocal = this.motion.posterLocal
      this.motion.sourceLC = this.motion.pageCorner()
      this.motion.sourceRC = this.motion.pageCorner()
      this.motion.flyStartLC = this.motion.sourceLC
      this.motion.flyStartRC = this.motion.sourceRC
      this.motion.isTicketSource = false
      this.motion.reopening = false
      this.motion.flyVisible = false
      this.releaseHidden()
    }
    this.motion.mode = 'enter'
    this.motion.enterTarget = 1
    this.motion.open = 0
    this.enterFromOpen = 0
    this.enterStartMs = Date.now()
    this.enterDurMs = detailEntryMillis
    this.startClock()
  }

  // 同实例在退场途中被用户点开另一场：复用当前详情页，从当前画面展开新场次。
  @Monitor('journal.detailSession')
  onSessionChange(): void {
    if (!this.alive || this.journal.detailSession === this.session) { return }
    this.session = this.journal.detailSession
    clearTimeout(this.pendingExitTimer)
    this.popScheduled = false
    this.pageAnimActive = false
    this.gestureLock = ''
    this.pullTracking = false
    this.pullActive = false

    // 先恢复旧原卡再测新来源海报（旧飞行封面仍保持当前画面用于无缝重开起点）。
    const oldFlyLocal = this.motion.flyVisible ? this.motion.flyRect() : this.measureDetailPosterLocal()
    this.releaseHidden()
    const idx = this.journal.pages.findIndex((f: Film): boolean => f.record.id === this.journal.selected)
    this.positionIndex = idx >= 0 ? idx : Math.min(Math.max(0, this.positionIndex), Math.max(0, this.journal.pages.length - 1))
    this.motion.pagePos = this.positionIndex
    this.motion.pull = 0
    this.motion.clickExit = 0
    this.motion.turn = 1
    this.motion.target = undefined
    const film = this.currentFilm()
    if (!film) { return }
    this.motion.posterLocal = this.measureDetailPosterLocal()

    if (this.journal.motionReduced) {
      this.motion.flyVisible = false
      this.motion.flyFilm = film
      this.motion.open = 1
      this.motion.mode = 'open'
      this.releaseHidden()
      return
    }
    this.motion.flyFilm = film
    this.motion.sourceLocal = oldFlyLocal
    this.motion.sourceLC = this.motion.pageCorner()
    this.motion.sourceRC = this.motion.pageCorner()
    this.motion.flyStartLC = this.motion.pageCorner()
    this.motion.flyStartRC = this.motion.pageCorner()
    this.motion.isTicketSource = false
    this.motion.reopening = true
    this.motion.flyVisible = true
    // 新来源原卡保持显示在底页（详情纸面全屏盖住），不隐藏新原卡以免落点错乱；
    // 详情海报页内保持隐藏直到飞行封面落位交接。
    this.motion.mode = 'enter'
    this.motion.enterTarget = 1
    this.motion.open = 0
    this.enterFromOpen = 0
    this.enterStartMs = Date.now()
    this.enterDurMs = Math.round(detailEntryMillis * 0.88)
    this.startClock()
  }

  // 编辑、删除、同步或筛选使 pages 变化：重新确认场次 ID 与来源，不再次展开。
  @Monitor('journal.pages')
  onPagesChange(): void {
    if (!this.alive || this.popScheduled) { return }
    const pages = this.journal.pages
    if (pages.length === 0) {
      this.releaseHidden()
      if (this.journal.routes.getAllPathName().indexOf('detail') >= 0) {
        this.popScheduled = true
        this.journal.routes.pop(false)
      }
      return
    }
    const idx = pages.findIndex((f: Film): boolean => f.record.id === this.journal.selected)
    const targetIdx = idx >= 0 ? idx : clamp(this.positionIndex, 0, pages.length - 1)
    this.positionIndex = targetIdx
    if (!this.pageAnimActive && this.gestureLock !== 'swipe') {
      this.motion.pagePos = targetIdx
    }
    this.journal.selected = pages[targetIdx].record.id
    // 若正在飞行交接且场次已变，立即释放隐藏卡片。
    if (this.motion.flyVisible && this.motion.flyFilm?.record.id !== this.journal.selected && !this.motion.isExiting()) {
      this.motion.flyVisible = false
      this.motion.open = 1
      this.motion.mode = 'open'
      this.releaseHidden()
    }
    setTimeout((): void => {
      if (this.alive && this.motion.mode === 'open') { this.updatePosterLocal() }
    }, 50)
  }

  private finishEntry(): void {
    this.motion.open = 1
    this.motion.pull = 0
    this.motion.mode = 'open'
    this.motion.flyVisible = false
    this.motion.flyFilm = undefined
    this.motion.reopening = false
    this.releaseHidden()
    this.updatePosterLocal()
    this.stopClockIfIdle()
  }

  // 取消下拉或返回继续展开。
  private startPullCancel(): void {
    if (this.motion.mode !== 'pullCancel') { this.motion.beginCancelSnapshot() }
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
    this.lastTickMs = Date.now()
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
      this.motion.mode === 'exitClick' || this.motion.mode === 'exitFallback' || this.pageAnimActive
    if (!busyAnim && !this.pullActive) { this.stopClock() }
  }

  private onFrame(): void {
    if (!this.alive || this.session !== this.journal.detailSession) { return }
    const now = Date.now()
    const dt = clamp(now - this.lastTickMs, 0, 64)
    this.lastTickMs = now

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
      if (!this.pullActive) {
        this.enterStartMs += 0
        const t = clamp((now - this.enterStartMs) / Math.max(1, this.enterDurMs), 0, 1)
        if (t < 0.5 && !this.motion.reopening) { this.updatePosterLocal() }
        this.motion.open = lerp(this.enterFromOpen, this.motion.enterTarget, t)
        if (this.motion.isTicketSource && !this.motion.reopening) {
          this.journal.tearProgress = Math.sin(Math.PI * segment(this.motion.open, 0, ticketTearEnd))
        }
        if (t >= 1) {
          this.journal.tearProgress = 0
          if (this.motion.enterTarget >= 1) {
            this.finishEntry()
          } else {
            // 入场途中立即返回：已收拢回来源海报，先让原卡接手再移除详情。
            this.completeExit()
          }
          return
        }
      }
    } else if (this.motion.mode === 'pullCancel') {
      const t = clamp((now - this.cancelStartMs) / Math.max(1, this.cancelDurMs), 0, 1)
      this.motion.setCancelProgress(t)
      this.motion.pull = this.cancelFromPull * (1 - t)
      this.motion.open = lerp(this.cancelFromOpen, 1, t)
      if (this.motion.isTicketSource && !this.motion.reopening) {
        this.journal.tearProgress = Math.sin(Math.PI * segment(this.motion.open, 0, ticketTearEnd))
      }
      if (t >= 1) {
        this.motion.pull = 0
        this.motion.open = 1
        if (this.motion.flyVisible) {
          this.finishEntry()
        } else {
          this.motion.mode = 'open'
        }
        this.updatePosterLocal()
      }
    } else if (this.motion.mode === 'pullExit' || this.motion.mode === 'exitFallback') {
      const t = clamp((now - this.exitStartMs) / Math.max(1, this.exitDurMs), 0, 1)
      this.motion.pull = lerp(this.exitFromValue, 1, t)
      const a = segment(this.motion.pull, this.motion.turn, 1)
      if (this.motion.mode === 'pullExit' && a >= 0.94 && !this.sourceRestored) {
        // 先让原卡接手，详情仍在下一拍移除。
        this.restoreSource()
      }
      if (t >= 1) {
        this.completeExit()
      }
    } else if (this.motion.mode === 'exitClick') {
      const t = clamp((now - this.exitStartMs) / Math.max(1, this.exitDurMs), 0, 1)
      this.motion.clickExit = lerp(this.exitFromValue, 1, t)
      if (this.motion.clickExit >= clickLanding && !this.sourceRestored) {
        this.restoreSource()
      }
      if (t >= 1) {
        this.completeExit()
      }
    }
    this.stopClockIfIdle()
  }

  private completeExit(): void {
    if (this.popScheduled || !this.alive || this.session !== this.journal.detailSession) { return }
    this.popScheduled = true
    this.stopClock()
    // 先恢复原卡，再立即移除详情（pop(false) 无系统二次动画），先让原卡接手再移除详情。
    this.releaseHidden()
    this.journal.routes.pop(false)
  }

  // 侧滑或返回按钮、下拉提交共用的退场入口。
  private requestDismiss(): void {
    if (!this.alive || this.popScheduled) { return }
    if (this.journal.motionReduced) {
      this.completeExit()
      return
    }
    if (this.motion.mode === 'exitClick' || this.motion.mode === 'pullExit' || this.motion.mode === 'exitFallback' ||
      (this.motion.mode === 'enter' && this.motion.enterTarget < 1)) {
      return
    }
    if (this.motion.mode === 'pull' && (this.pullActive || this.motion.pull > 0.001)) {
      this.pullTracking = false
      this.pullActive = false
      this.gestureLock = ''
      this.startPullCommit()
      return
    }
    if (this.motion.mode === 'pullCancel') {
      this.startPullCommit()
      return
    }
    // 展开尚未结束：直接沿入场曲线反向收回来源海报（或短距离退出）。
    if (this.motion.mode === 'enter' && this.motion.open < 0.999) {
      const film = this.currentFilm()
      const fresh = film ? this.measureSource(film.record.id) : undefined
      if (fresh && this.motion.flyVisible && !this.motion.reopening) {
        this.motion.mode = 'enter'
        this.motion.enterTarget = 0
        this.motion.sourceLocal = {
          x: fresh.rect.x - this.motion.originWinX, y: fresh.rect.y - this.motion.originWinY,
          width: fresh.rect.width, height: fresh.rect.height
        }
        this.motion.sourceLC = fresh.leftCorner
        this.motion.sourceRC = fresh.rightCorner
        this.enterFromOpen = this.motion.open
        this.enterStartMs = Date.now()
        this.enterDurMs = Math.max(150, this.motion.open * detailEntryMillis)
        this.startClock()
      } else {
        this.startFallbackExit(0)
      }
      return
    }
    // 已完全展开：点击/侧滑提交统一退场。先确定当前场次来源落点（必要时底页露出前完成定位）。
    this.motion.open = 1
    this.prepareExitLanding(false)
  }

  // 当前场次落点测量与「露出前定位」。
  private prepareExitLanding(fromPull: boolean, allowReveal: boolean = true): void {
    const film = this.currentFilm()
    if (!film) {
      this.startFallbackExit(fromPull ? this.motion.pull : 0)
      return
    }
    let target = this.measureSource(film.record.id)
    if (!target && allowReveal && this.canRevealSource(film)) {
      // 底页仍被详情纸面盖住时立即无动画定位当前场次，并在测量后再播退场。
      const ok = this.journal.revealSource(this.journal.originPage, film.record.id)
      if (ok) {
        const expectedSession = this.session
        clearTimeout(this.pendingExitTimer)
        const poll = (attempt: number): void => {
          this.pendingExitTimer = setTimeout((): void => {
            if (!this.alive || this.popScheduled || this.session !== expectedSession) { return }
            // 等待期间若已通过其他路径（下拉松手/再次 Back/横翻后手势）进入退场，不再二次触发重置动画。
            if (this.motion.mode === 'exitClick' || this.motion.mode === 'pullExit' || this.motion.mode === 'exitFallback') {
              return
            }
            const cur = this.currentFilm()
            if (!cur) {
              this.startFallbackExit(fromPull ? this.motion.pull : 0)
              return
            }
            if (cur.record.id !== film.record.id) {
              // 预定位窗口内横翻切换了场次：按最新当前场次重新定位一次（最多一轮），保证落点与飞行场次一致。
              if (allowReveal) {
                this.prepareExitLanding(fromPull, false)
              } else {
                this.finishExitLanding(this.measureSource(cur.record.id), fromPull)
              }
              return
            }
            const reTarget = this.measureSource(film.record.id)
            if (reTarget || attempt >= 6) {
              this.finishExitLanding(reTarget, fromPull)
            } else {
              // 新行挂载晚于首帧测量时短间隔复测，避免过早落入 fallback 而丢掉当前场次落点。
              poll(attempt + 1)
            }
          }, attempt === 0 ? 48 : 32)
        }
        poll(0)
        return
      }
    }
    this.finishExitLanding(target, fromPull)
  }

  private canRevealSource(film: Film): boolean {
    const prefix = this.journal.origin
    if (prefix !== 'wall-' && prefix !== 'found-' && prefix !== 'visits-' && prefix !== 'venue-') { return false }
    return this.journal.hasReveal(this.journal.originPage) && !!film && this.journal.byId.has(film.record.id)
  }

  private finishExitLanding(target: SourceTarget | undefined, fromPull: boolean): void {
    clearTimeout(this.pendingExitTimer)
    if (!this.alive || this.popScheduled) { return }
    const film = this.currentFilm()
    if (fromPull || this.motion.pull > 0.001) {
      if (!target) {
        this.startFallbackExit(this.motion.pull)
        return
      }
      this.motion.target = target
      this.motion.mode = 'pullExit'
      this.motion.turn = Math.min(0.99, this.motion.pull)
      this.exitFromValue = this.motion.pull
      this.exitStartMs = Date.now()
      this.exitDurMs = Math.max(110, (1 - this.exitFromValue) * detailGestureMillis)
      // 退场期间隐藏来源海报，落位接近完成时先恢复原卡再移除详情。
      if (film) { this.hideSource(this.journal.origin + film.record.id) }
      this.startClock()
      return
    }
    if (!target || !film) {
      this.startFallbackExit(0)
      return
    }
    // 点击/系统侧滑退场：起点取当前屏幕上详情海报（或当前飞行封面）的位置，落点固定为目标来源矩形。
    const startLocal = this.motion.flyVisible ? this.motion.flyRect() : this.measureDetailPosterLocal()
    this.motion.flyFilm = film
    this.motion.clickFlyStart = startLocal
    this.motion.flyStartLC = this.motion.flyVisible ? this.motion.flyLeftCorner() : this.motion.pageCorner()
    this.motion.flyStartRC = this.motion.flyVisible ? this.motion.flyRightCorner() : this.motion.pageCorner()
    this.motion.flyVisible = true
    this.motion.target = target
    this.motion.pull = 0
    this.hideSource(this.journal.origin + film.record.id)
    this.motion.mode = 'exitClick'
    this.motion.clickExit = 0
    this.exitFromValue = 0
    this.exitStartMs = Date.now()
    this.exitDurMs = detailExitMillis
    this.startClock()
  }

  private startFallbackExit(fromPull: number): void {
    clearTimeout(this.pendingExitTimer)
    this.motion.beginPullSnapshot()
    this.motion.target = undefined
    this.motion.mode = 'exitFallback'
    this.motion.flyVisible = false
    this.releaseHidden()
    this.motion.pull = fromPull
    this.motion.turn = Math.min(0.99, fromPull)
    this.exitFromValue = fromPull
    this.exitStartMs = Date.now()
    this.exitDurMs = Math.max(120, (1 - fromPull) * detailExitMillis)
    this.startClock()
  }

  private startPullCommit(): void {
    if (this.motion.pull <= 0.001) {
      this.motion.pull = 0
      this.motion.mode = this.motion.open >= 1 ? 'open' : 'enter'
      return
    }
    this.prepareExitLanding(true)
  }

  // 顶部下拉跟踪：与内部纵向滚动和横翻通过方向判定及 gestureLock 互斥。
  private trackPullTouch(event: TouchEvent): void {
    const finger = event.changedTouches[0]
    if (!finger || !this.alive || this.journal.pages.length === 0) { return }
    if (this.motion.isExiting()) { return }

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
      this.pullLastTime = Date.now()
      this.pullVelocityY = 0
      // 正在回弹途中再次抓住页面：从当前画面位移接着拉。
      this.pullBaseOffset = this.motion.mode === 'pullCancel' ?
        detailPullResistance * this.motion.pull / pullRange : 0
      this.pullTotalVp = this.pullBaseOffset
      return
    }
    if (!this.pullTracking) { return }
    if (event.type === TouchType.Move) {
      const dy = finger.windowY - this.pullStartY
      const dx = finger.windowX - this.pullStartX
      if (!this.pullActive) {
        if (this.gestureLock === 'swipe') { this.pullTracking = false; return }
        if (dy > pullSlop && dy > Math.abs(dx) * 1.25) {
          this.pullActive = true
          this.gestureLock = 'pull'
          this.motion.beginPullSnapshot()
          this.pageAnimActive = false
          // 入场中被下拉打断：冻结当前展开画面，整页随之跟手缩小下移。
          this.motion.mode = 'pull'
          this.motion.turn = 1
          this.motion.pull = 0
          this.startClock()
        } else if (Math.abs(dx) > dy * 1.3 && Math.abs(dx) > pullSlop) {
          this.pullTracking = false
          return
        } else {
          return
        }
      }
      const now = Date.now()
      const vy = (finger.windowY - this.pullLastY) / Math.max(1, now - this.pullLastTime) * 1000
      this.pullVelocityY = this.pullVelocityY * 0.4 + vy * 0.6
      this.pullLastY = finger.windowY
      this.pullLastTime = now
      this.pullTotalVp = Math.max(0, this.pullBaseOffset + (finger.windowY - this.pullStartY))
      this.motion.pull = clamp(pullRange * this.pullTotalVp / (this.pullTotalVp + detailPullResistance), 0, 0.98)
      this.motion.mode = 'pull'
      return
    }
    // Up / Cancel
    this.pullTracking = false
    if (!this.pullActive) { return }
    this.pullActive = false
    this.gestureLock = ''
    const released = event.type === TouchType.Up
    const commit = released &&
      (this.pullTotalVp > detailPullThreshold || (this.pullTotalVp > pullSlop * 1.5 && this.pullVelocityY > pullCommitVelocity))
    if (commit) {
      this.startPullCommit()
    } else {
      this.startPullCancel()
    }
  }

  private currentScrollerOffset(): number {
    return this.motion.scrollTopOf(this.positionIndex)
  }

  // 横翻：基于单一 pagePos 的三页容器，手势、连翻、中途反向与退场共用同一状态源。
  private onPagePanStart(): void {
    if (!this.alive || this.journal.pages.length <= 1 || this.motion.isExiting()) { return }
    this.gestureLock = 'swipe'
    this.pullTracking = false
    if (this.pullActive || this.motion.pull > 0) {
      this.pullActive = false
      this.motion.pull = 0
    }
    // 展开中途横翻立即完成当前飞行交棒，保证新页海报立即正常显示。
    if (this.motion.mode === 'enter' || this.motion.mode === 'pullCancel' || this.motion.flyVisible) {
      this.motion.pull = 0
      this.finishEntry()
    }
    this.pageAnimActive = false
    this.pageDragStartPos = this.motion.pagePos
  }

  private onPagePanUpdate(offsetX: number): void {
    if (this.gestureLock !== 'swipe') { return }
    const maxIdx = Math.max(0, this.journal.pages.length - 1)
    const raw = this.pageDragStartPos - offsetX / Math.max(1, this.motion.stageW)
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
    if (target === this.motion.pagePos && !this.pageAnimActive) {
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
        this.motion.flyVisible = false
        this.releaseHidden()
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
    for (let i = anchor - 1; i <= anchor + 1; i++) {
      if (i >= 0 && i < total) { list.push({ index: i, film: this.journal.pages[i] }) }
    }
    return list
  }

  private detailClipShape(): PathShape | undefined {
    const f = this.motion.frame()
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
    Stack({ alignContent: Alignment.TopStart }) {
      Column() {
        if (this.journal.pages.length > 0 && !this.motion.contentGone() && this.motion.mode !== 'pullExit') {
          DetailActions({
            positionNumber: this.positionIndex + 1, total: this.journal.pages.length, reduced: this.journal.motionReduced,
            goBack: (): void => this.requestDismiss(),
            playFrom: (): void => {
              if (!this.motion.isExiting()) { this.journal.play(0, this.journal.selected) }
            },
            share: (): void => {
              if (!this.motion.isExiting()) { this.journal.share(this.journal.selected) }
            },
            edit: (): void => {
              if (!this.motion.isExiting() && this.journal.pages[this.positionIndex]) {
                this.journal.edit(this.journal.pages[this.positionIndex])
              }
            }
          })
        }
      }
      .width('100%').padding(this.journal.insets.topAndSides)
      .scale({ x: this.motion.frame().scaleX, y: this.motion.frame().scaleY, centerX: 0, centerY: 0 })
    }
    .width('100%')
    .translate({ x: this.motion.frame().tx, y: this.motion.frame().ty })
    .opacity(this.motion.ready ? this.motion.infoAlpha() : 0)
    .hitTestBehavior(this.motion.actionsVisible() ? HitTestMode.Default : HitTestMode.None)
    .enabled(!this.motion.isExiting())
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
                .opacity(this.motion.paperOpacity())
                .shadow({
                  radius: detailShadow * (1 - this.motion.paperOpacity()) + 12 * this.shadowStrength(),
                  offsetY: 6 * this.shadowStrength(), color: '#22000000'
                })

              // 翻页外的背景混色层（受同一圆角外框裁切）
              DetailBackdrop({ journal: this.journal, motion: this.motion, pages: this.journal.pages })

              // 翻页容器与顶栏共用纸面圆角外框裁切与透明度
              if (!this.motion.contentGone()) {
                Stack({ alignContent: Alignment.TopStart }) {
                  Stack({ alignContent: Alignment.TopStart }) {
                    ForEach(this.visibleSlots(), (slot: PageSlot) => {
                      DetailPageContent({ film: slot.film, journal: this.journal, motion: this.motion,
                        pageIndex: slot.index, wide: this.wide,
                        onScrollTop: (index: number, top: number): void => { this.motion.setScrollTop(index, top) } })
                      .width(this.motion.stageW).height(this.motion.stageH).position({ x: 0, y: 0 })
                      .translate({ x: (slot.index - this.motion.pagePos) * this.motion.stageW, y: 0 })
                    }, (slot: PageSlot): string => slot.film.record.id)
                  }
                  .id('details').width('100%').height('100%').clip(true)
                  .hitTestBehavior(this.motion.passThrough() ? HitTestMode.None : HitTestMode.Default)
                  .parallelGesture(PanGesture({ direction: PanDirection.Horizontal, distance: 10 })
                    .onActionStart((): void => this.onPagePanStart())
                    .onActionUpdate((e: GestureEvent): void => this.onPagePanUpdate(e.offsetX))
                    .onActionEnd((e: GestureEvent): void => this.onPagePanEnd(e.velocityX))
                    .onActionCancel((): void => {
                      if (this.gestureLock === 'swipe') { this.gestureLock = ''; this.animatePageTo(this.positionIndex) }
                    }))
                  .onTouch((e: TouchEvent): void => this.trackPullTouch(e))
                }
                .width('100%').height('100%')
                .opacity(this.motion.contentAlpha())
              }
            }
            .width(this.motion.stageW).height(this.motion.stageH)
            .clipShape(this.detailClipShape())

            // 飞行海报独立在纸面透明度与裁切之外，纸面淡出/裁切不误裁海报，下拉打断时仍随外层缩放平移。
            FlyingPosterView({ motion: this.motion })
          }
          .width(this.motion.stageW).height(this.motion.stageH)
          .scale({ x: this.motion.frame().scaleX, y: this.motion.frame().scaleY, centerX: 0, centerY: 0 })
        }
        .width(this.motion.stageW).height(this.motion.stageH)
        .translate({ x: this.motion.frame().tx, y: this.motion.frame().ty })
        .opacity(this.motion.ready ? 1 : 0)
      }
      .width('100%').height('100%').id('detailStage')
      .hitTestBehavior(this.motion.passThrough() ? HitTestMode.None : HitTestMode.Default)
      .onAreaChange((oldArea: Area, area: Area): void => { this.onStageArea(area) })
    }
    .title({ builder: this.topActions, height: this.journal.insets.top + 60 }, floatingTitle)
    .hideBackButton(true).mode(NavDestinationMode.DIALOG).backgroundColor(Color.Transparent)
    .hitTestBehavior(this.motion.passThrough() ? HitTestMode.None : HitTestMode.Default)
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
    const f = this.motion.frame()
    return clamp(f.elevation / detailShadow, 0, 1)
  }
}
