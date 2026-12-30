import { common } from '@kit.AbilityKit'
import { AnimatorResult, LengthMetrics, window } from '@kit.ArkUI'
import { KeyCode } from '@kit.InputKit'
import { styleBars } from '../model/WindowLayout'
import { Journal } from '../model/Journal'
import { Film, RecordCustomField } from '../model/Library'
import { amber, iconColor, MediaMaterial, mono, paper, themeColor, PageFocus, PlaybackMaterial, supportsPlaybackGlass } from './Design'
import { backdropIndices, Poster, CoverImage, PrintBadge } from './Poster'
import { Barcode, Perforation, TicketTags } from './Ticket'

function screeningCaption(film: Film): string {
  return film.relativeDate ? '待看 · ' + film.relativeDate :
    '第 ' + film.ordinal + ' 部 · ' + film.viewingYear + ' 年第 ' + film.yearOrdinal + ' 部'
}

function shuffleFilms(films: Film[], first?: Film): Film[] {
  const result = films.filter((film: Film): boolean => film.record.id !== first?.record.id)
  for (let i = result.length - 1; i > 0; i--) {
    const other = Math.floor(Math.random() * (i + 1))
    const f = result[i]
    result[i] = result[other]
    result[other] = f
  }
  if (first) { result.unshift(first) }
  return result
}

function clampNum(v: number, lo: number, hi: number): number {
  return Math.max(lo, Math.min(hi, v))
}

@ComponentV2
export struct ScreeningPage {
  @Require @Param journal: Journal
  @Local order: Film[] = []
  @Local current: number = 0
  @Local positionIndex: number = 0
  @Local playing: boolean = true
  @Local shuffled: boolean = false
  @Local turned: boolean = false
  @Local visible: boolean = true
  @Local controlsMounted: boolean = true
  @Local controlsAlpha: number = 1
  @Local dragging: boolean = false
  @Local scrubbing: boolean = false
  @Local windowWidth: number = 0
  @Local tall: number = 0
  @Local captionHeight: number = 0
  private win?: window.Window
  private showing: boolean = false
  private nextFilm: number = -1
  private hide: number = -1
  private focusTimer: number = -1
  private hideAfterDrag: boolean = false
  private controlsSeq: number = 0
  private dragOrigin: number = 0
  private clockRunning: boolean = false
  private posVelocity: number = 0
  private springTarget: number = 0
  private lastTickMs: number = 0
  private frameCb = (): void => { this.onPosFrame() }

  aboutToAppear(): void {
    this.playing = !this.journal.reading
    this.shuffled = this.journal.shuffle
    this.order = this.shuffled ? shuffleFilms(this.journal.reel) : this.journal.reel
    this.current = this.shuffled ? 0 : Math.max(0, Math.min(Math.max(0, this.order.length - 1), this.journal.reelStart))
    this.positionIndex = this.current
  }

  private windowEvent = (event: window.WindowEventType): void => {
    if (event !== window.WindowEventType.WINDOW_ACTIVE || !this.showing) { return }
    try { this.getUIContext().getFocusController().requestFocus('screening') }
    catch { console.warn('放映页暂时无法接收键盘输入') }
  }

  private async show(): Promise<void> {
    this.showing = true
    try {
      this.win = await window.getLastWindow(this.getUIContext().getHostContext() as common.UIAbilityContext)
      if (!this.showing) { return }
      this.win.on('windowEvent', this.windowEvent)
      this.windowEvent(window.WindowEventType.WINDOW_ACTIVE)
      clearTimeout(this.focusTimer)
      this.focusTimer = setTimeout((): void => {
        if (!this.showing) { return }
        this.windowEvent(window.WindowEventType.WINDOW_ACTIVE)
      }, 80)
    } catch {
      this.journal.problem = '暂时无法设置放映窗口'
    }
    if (this.showing) {
      this.windowMode(true)
      this.reveal()
      this.armAutoAdvance()
    }
  }

  private leave(): void {
    if (!this.showing) { return }
    this.showing = false
    clearTimeout(this.nextFilm)
    clearTimeout(this.hide)
    clearTimeout(this.focusTimer)
    this.stopPosClock()
    try { this.win?.off('windowEvent', this.windowEvent) }
    catch { console.warn('放映窗口已关闭') }
    this.windowMode(false)
  }

  aboutToDisappear(): void {
    this.leave()
    this.journal.reel = []
  }

  @Monitor('journal.reading')
  readerChanged(): void {
    if (this.journal.reading) { this.playing = false }
    this.reveal()
    this.armAutoAdvance()
  }

  @Monitor('journal.foreground')
  activeChanged(): void {
    const active = this.journal.foreground && this.showing
    clearTimeout(this.nextFilm)
    clearTimeout(this.hide)
    this.hideAfterDrag = false
    if (!active) {
      this.dragging = false
      this.scrubbing = false
      this.stopPosClock()
      this.current = this.centerIndex
      this.positionIndex = this.current
    }
    this.windowMode(active)
    if (active) {
      this.reveal()
      this.armAutoAdvance()
    }
  }

  private async windowMode(active: boolean): Promise<void> {
    const win = this.win
    if (!win) { return }
    try {
      const dark = active || (themeColor(this.getUIContext(), paper) & 255) < 128
      await Promise.all([
        win.setWindowKeepScreenOn(active),
        styleBars(win, dark),
        win.setWindowSystemBarEnable(active ? [] : ['status', 'navigation']),
        win.setSpecificSystemBarEnabled('navigationIndicator', !active, false)
      ])
    } catch {
      if (active) { this.journal.problem = '无法切换放映窗口' }
    }
  }

  private advancing(): boolean {
    return this.journal.foreground && this.showing && this.playing && !this.turned &&
      !this.dragging && !this.scrubbing && !this.journal.reading
  }

  private canAutoHide(): boolean {
    return this.playing && !this.turned && !this.scrubbing && !this.dragging &&
      !this.journal.reading && this.journal.foreground
  }

  private armAutoAdvance(): void {
    clearTimeout(this.nextFilm)
    if (this.advancing() && this.order.length > 1) {
      this.nextFilm = setTimeout((): void => { this.move(1, false) }, 6000)
    }
  }

  private scheduleHide(): void {
    clearTimeout(this.hide)
    if (this.visible && this.canAutoHide()) {
      this.hide = setTimeout((): void => this.onHideDue(), 3500)
    }
  }

  private onHideDue(): void {
    if (!this.visible) { return }
    if (this.dragging || this.scrubbing) {
      // 隐藏到期时手指仍在拖动：记下意图，等松手后再隐藏。
      if (this.playing && !this.turned && !this.journal.reading) { this.hideAfterDrag = true }
      return
    }
    if (this.canAutoHide()) { this.hideControlsNow() }
  }

  private hideControlsNow(): void {
    clearTimeout(this.hide)
    this.hideAfterDrag = false
    this.visible = false
    const seq = ++this.controlsSeq
    if (this.journal.motionReduced) {
      this.controlsAlpha = 0
      this.controlsMounted = false
      return
    }
    this.getUIContext().animateTo({
      duration: 240, curve: Curve.EaseOut,
      onFinish: (): void => {
        if (!this.visible && seq === this.controlsSeq) { this.controlsMounted = false }
      }
    }, (): void => { this.controlsAlpha = 0 })
  }

  private reveal(): void {
    clearTimeout(this.hide)
    this.hideAfterDrag = false
    this.visible = true
    this.controlsMounted = true
    this.controlsSeq++
    if (this.journal.motionReduced) {
      this.controlsAlpha = 1
    } else {
      this.getUIContext().animateTo({ duration: 240, curve: Curve.EaseOut }, (): void => { this.controlsAlpha = 1 })
    }
    this.scheduleHide()
  }

  private toggleControls(): void {
    if (this.visible) { this.hideControlsNow() } else { this.reveal() }
  }

  private restartAfterAction(): void {
    this.armAutoAdvance()
    if (this.hideAfterDrag) {
      this.hideAfterDrag = false
      if (this.canAutoHide()) { this.hideControlsNow(); return }
    }
    if (this.visible) { this.scheduleHide() }
  }

  private goTo(index: number, revealControls: boolean = true, immediate: boolean = false): void {
    const last = Math.max(0, this.order.length - 1)
    const target = clampNum(Math.round(index), 0, last)
    this.turned = false
    this.current = target
    const dist = Math.abs(target - this.positionIndex)
    if (immediate || this.journal.motionReduced || dist > Math.max(4, this.order.length / 2)) {
      this.stopPosClock()
      this.positionIndex = target
    } else {
      this.springTarget = target
      this.startPosClock()
    }
    this.armAutoAdvance()
    if (revealControls) { this.reveal() }
  }

  // 舞台点击统一按本地横坐标分流，避免 3D 旋转卡命中轮廓偏差和子卡点击冒泡误触控制栏显隐。
  // 中间卡区：翻面/翻回；左右侧边卡区：有相邻影片时只跳片（不翻面、不改变控制栏显隐），到顶/到底的两侧空区视作空白轻点。
  private onStageTap(e: ClickEvent): void {
    const w = this.stageWidthVp
    const half = w / 2
    const centerHalf = this.cover * .44
    const x = e.x
    if (x < half - centerHalf) {
      if (this.centerIndex > 0) { this.goTo(this.centerIndex - 1, false) } else { this.toggleControls() }
    } else if (x > half + centerHalf) {
      if (this.centerIndex < this.order.length - 1) { this.goTo(this.centerIndex + 1, false) } else { this.toggleControls() }
    } else {
      this.flip()
    }
  }

  @Computed
  get stageWidthVp(): number { return this.landscape ? this.span * .58 : this.span }

  private move(delta: number, user: boolean = true): void {
    const n = this.order.length
    if (!n) { return }
    const next = (((this.current + delta) % n) + n) % n
    this.goTo(next, user)
  }

  private shuffle(): void {
    const film = this.order[this.centerIndex]
    this.stopPosClock()
    this.shuffled = !this.shuffled
    const nextOrder = this.shuffled ? shuffleFilms(this.journal.reel, film) : this.journal.reel
    const idx = Math.max(0, nextOrder.indexOf(film))
    this.order = nextOrder
    this.current = idx
    this.positionIndex = idx
    this.turned = false
    this.reveal()
    this.armAutoAdvance()
  }

  private toggle(): void {
    this.playing = !this.playing
    if (this.playing) { this.turned = false }
    this.reveal()
    this.armAutoAdvance()
  }

  private flip(): void {
    this.current = this.centerIndex
    this.turned = !this.turned
    this.settleTargetOnly(this.current)
    if (this.visible) { this.scheduleHide() }
    this.armAutoAdvance()
  }

  private settleTargetOnly(target: number): void {
    if (this.journal.motionReduced || Math.abs(target - this.positionIndex) > Math.max(4, this.order.length / 2)) {
      this.stopPosClock()
      this.positionIndex = target
      return
    }
    this.springTarget = target
    this.startPosClock()
  }

  private startPosClock(): void {
    if (this.clockRunning) { return }
    this.lastTickMs = this.journal.frames.timeMs
    this.journal.frames.start(this.frameCb)
    this.clockRunning = true
  }

  private stopPosClock(): void {
    if (this.clockRunning) {
      this.journal.frames.stop(this.frameCb)
      this.clockRunning = false
    }
    this.posVelocity = 0
  }

  private onPosFrame(): void {
    if (!this.clockRunning) { return }
    const now = this.journal.frames.timeMs
    const dt = Math.max(0, (now - this.lastTickMs) / 1000)
    this.lastTickMs = now
    // 按显示时钟求临界阻尼的解析解，目标改变时保留当前速度。
    const omega = 17
    const x = this.positionIndex
    const distance = x - this.springTarget
    const slope = this.posVelocity + omega * distance
    const decay = Math.exp(-omega * dt)
    let next = this.springTarget + (distance + slope * dt) * decay
    this.posVelocity = (this.posVelocity - omega * slope * dt) * decay
    const last = Math.max(0, this.order.length - 1)
    // 边缘拉伸松手后从屏幕上的位置回弹。
    next = clampNum(next, Math.min(0, x), Math.max(last, x))
    if (Math.abs(this.springTarget - next) < 0.003 && Math.abs(this.posVelocity) < 0.04) {
      next = this.springTarget
      this.positionIndex = next
      this.stopPosClock()
      return
    }
    this.positionIndex = next
  }

  private edgePos(raw: number): number {
    const last = Math.max(0, this.order.length - 1)
    if (raw < 0) { return Math.max(-0.35, raw * 0.25) }
    if (raw > last) { return Math.min(last + 0.35, last + (raw - last) * 0.25) }
    return raw
  }

  private panStart(): void {
    this.stopPosClock()
    this.dragging = true
    this.turned = false
    this.dragOrigin = this.positionIndex
    this.current = this.centerIndex
    clearTimeout(this.nextFilm)
  }

  private panUpdate(offsetX: number): void {
    if (!this.dragging) { return }
    const stride = Math.max(40, this.cover * 0.72)
    const last = this.order.length - 1
    const edge = clampNum(this.dragOrigin, 0, last)
    this.positionIndex = this.edgePos(edge + (this.dragOrigin - edge) * 4 - offsetX / stride)
  }

  private panFinish(velocityX: number, cancelled: boolean): void {
    if (!this.dragging) { return }
    const stride = Math.max(40, this.cover * 0.72)
    const origin = clampNum(this.dragOrigin, 0, Math.max(0, this.order.length - 1))
    let target: number
    if (cancelled) {
      target = clampNum(Math.round(origin), 0, Math.max(0, this.order.length - 1))
    } else {
      const velPages = -velocityX / stride
      const rawTarget = Math.round(this.positionIndex + velPages * 0.22)
      const lo = Math.max(0, Math.floor(origin) - 4)
      const hi = Math.min(this.order.length - 1, Math.ceil(origin) + 4)
      target = clampNum(rawTarget, lo, hi)
    }
    this.dragging = false
    this.current = target
    this.settleTargetOnly(target)
    this.armAutoAdvance()
    if (this.hideAfterDrag) {
      this.hideAfterDrag = false
      if (this.canAutoHide()) { this.hideControlsNow() }
    }
  }

  private scrubChange(n: number, mode: SliderChangeMode): void {
    const last = Math.max(0, this.order.length - 1)
    if (mode === SliderChangeMode.Begin) {
      this.scrubbing = true
      this.stopPosClock()
      this.turned = false
      clearTimeout(this.nextFilm)
      clearTimeout(this.hide)
      this.positionIndex = clampNum(n, 0, last)
      return
    }
    if (mode === SliderChangeMode.Moving) {
      if (!this.scrubbing) {
        this.scrubbing = true
        this.stopPosClock()
        this.turned = false
        clearTimeout(this.nextFilm)
        clearTimeout(this.hide)
      }
      this.positionIndex = clampNum(n, 0, last)
      return
    }
    this.scrubbing = false
    this.turned = false
    this.current = clampNum(Math.round(n), 0, last)
    this.settleTargetOnly(this.current)
    this.restartAfterAction()
  }

  private handleKey(event: KeyEvent): boolean {
    if (event.type !== KeyType.Down) { return false }
    switch (event.keyCode) {
      case KeyCode.KEYCODE_DPAD_LEFT: this.move(-1); break
      case KeyCode.KEYCODE_DPAD_RIGHT: this.move(1); break
      case KeyCode.KEYCODE_SPACE: this.toggle(); break
      case KeyCode.KEYCODE_DPAD_CENTER:
      case KeyCode.KEYCODE_ENTER: this.flip(); break
      case KeyCode.KEYCODE_ESCAPE:
        if (this.turned) { this.flip() } else { this.journal.back() }
        break
      default: return false
    }
    return true
  }

  @Computed
  get centerIndex(): number {
    return clampNum(Math.round(this.positionIndex), 0, Math.max(0, this.order.length - 1))
  }
  @Computed
  get sliderValue(): number {
    return clampNum(this.positionIndex, 0, Math.max(0, this.order.length - 1))
  }
  @Computed
  get film(): Film { return this.order[this.centerIndex] }
  @Computed
  get span(): number { return this.windowWidth - this.journal.insets.left - this.journal.insets.right }
  @Computed
  get landscape(): boolean { return this.tall < 455 && this.span > this.tall }
  // 手势条淡出时系统已上报零高度，给播放键保留底边触摸空间。
  @Computed
  get playbackInset(): number { return Math.max(this.journal.insets.bottom, 20) }
  @Computed
  get cover(): number {
    if (this.landscape) { return Math.min(this.span * .33, this.tall * .44) }
    const stageHeight = Math.max(0, this.tall - 150 - this.journal.insets.top - this.playbackInset - this.captionHeight)
    return Math.min(this.span * .62, this.tall * .31, stageHeight / 1.89, 260)
  }
  @Computed
  get radius(): number { return this.span > this.tall ? 5 : 3 }
  @Computed
  get visibleCards(): number[] {
    const pages: number[] = []
    const limit = Math.min(this.order.length - 1, this.centerIndex + this.radius)
    for (let i = Math.max(0, this.centerIndex - this.radius); i <= limit; i++) { pages.push(i) }
    return pages
  }

  @Builder
  backdrop() {
    Repeat<number>(backdropIndices(this.sliderValue)).each((page: RepeatItem<number>) => {
      Stack() {
        Row().width('100%').height('100%').linearGradient({ angle: 180, colors: [
          ['#3A' + this.order[page.item].topColor.slice(1), 0], ['#64' + this.order[page.item].topColor.slice(1), .36],
          ['#080605', .59], ['#000000', 1]
        ] })
        if (this.order[page.item].poster?.poster) {
          CoverImage({ path: this.order[page.item].poster?.poster ?? '', pixels: 342, backdrop: true }).opacity(.26)
        }
      }.width('100%').height('100%').backgroundColor(Color.Black).hitTestBehavior(HitTestMode.None)
      .opacity(Math.min(1, 1 + this.sliderValue - page.item))
    }).key((index: number): string => this.order[index].record.id)
    Row().width('100%').height('100%').hitTestBehavior(HitTestMode.None).linearGradient({ angle: 180, colors: [
      ['#59000000', 0], ['#00080605', .33], ['#080605', .67], ['#000000', 1]
    ] })
  }

  @Builder
  stage() {
    Stack({ alignContent: Alignment.Top }) {
      Repeat<number>(this.visibleCards).each((i: RepeatItem<number>) => {
        ReelCard({ film: this.order[i.item], cardWidth: this.cover, radius: this.radius, delta: i.item - this.positionIndex,
          turned: i.item === this.centerIndex && this.turned,
          reduced: this.journal.motionReduced })
          .zIndex(10 - Math.abs(this.centerIndex - i.item)).id('cover-' + this.order[i.item].record.id)
      }).key((i: number): string => this.order[i].record.id)
      Row().width('100%').height(this.cover * .38).position({ bottom: 0 }).zIndex(12)
        .linearGradient({ angle: 180, colors: [['#00080605', 0], ['#080605', 1]] }).hitTestBehavior(HitTestMode.None)
    }.width(this.stageWidthVp).height(this.cover * 1.89)
    .clip(true).id('stage').gesture(PanGesture({ direction: PanDirection.Horizontal, distance: 8 })
      .onActionStart((): void => this.panStart())
      .onActionUpdate((e: GestureEvent): void => this.panUpdate(e.offsetX))
      .onActionEnd((e: GestureEvent): void => this.panFinish(e.velocityX, false))
      .onActionCancel((): void => this.panFinish(0, true)))
    .onClick((e: ClickEvent): void => this.onStageTap(e))
  }

  @Builder
  caption() {
    Column({ space: 6 }) {
      Text(screeningCaption(this.film)).id('playCaption')
        .fontColor(amber).fontSize(11).letterSpacing(1.5).fontWeight(FontWeight.Medium).maxLines(1)
      Text(this.film.record.title).fontSize(23).fontWeight(FontWeight.Bold).fontColor(Color.White).textAlign(TextAlign.Center)
        .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).id('playTitle')
      Text(this.film.fullDate + (this.film.record.cinema ? '  ·  ' + this.film.record.cinema : ''))
        .accessibilityText(this.film.spokenDate + (this.film.record.cinema ? '，' + this.film.record.cinema : ''))
        .fontSize(13).fontColor('#BFFFFFFF').textAlign(TextAlign.Center).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
      ProjectionFormats({ film: this.film })
    }.width(this.landscape ? this.span * .42 : this.span).padding({ left: 16, right: 16, top: this.landscape ? 0 : 10 })
    .onAreaChange((old: Area, area: Area): void => { this.captionHeight = Number(area.height) })
    .onClick((): void => this.toggleControls())
  }

  get railWidth(): number { return this.landscape ? 176 : Math.max(22, Math.min(274, this.span - 38)) }

  @Builder
  scrubber() {
    if (this.order.length > 1) {
      Stack() {
        Row().height(3).width('calc(100% - 22vp)').borderRadius(2).backgroundColor('#39FFFFFF').hitTestBehavior(HitTestMode.None)
        Row().width(22).height(5).backgroundColor(amber).borderRadius(3).hitTestBehavior(HitTestMode.None)
          .position({ top: 17.5, left: (this.railWidth - 22) * this.sliderValue / (this.order.length - 1) })
        Slider({ value: this.sliderValue, min: 0, max: this.order.length - 1, step: .01, style: SliderStyle.OutSet })
          .width('100%').height(40).blockColor(Color.Transparent).selectedColor(Color.Transparent)
          .blockSize({ width: 22, height: 22 }).trackThickness(3).trackColor(Color.Transparent)
          .id('scrubber').accessibilityText('放映进度，第' + (this.centerIndex + 1) + ' 部，共' + this.order.length + ' 部')
          .onChange((n: number, mode: SliderChangeMode): void => this.scrubChange(n, mode))
      }.width(this.railWidth).height(40)
    }
  }

  @Builder
  transport() {
    Row({ space: 1 }) {
      Image($r('app.media.advance')).fillColor(Color.White).width(44).height(44).padding(12).rotate({ angle: 180 })
        .id('previous').accessibilityText('上一部').onClick((): void => this.move(-1))
      Image(this.playing ? $r('app.media.pause') : $r('app.media.play')).fillColor(Color.White)
        .width(44).height(44).padding(12).id('pause').accessibilityText(this.playing ? '暂停' : '播放')
        .onClick((): void => this.toggle())
      Image($r('app.media.advance')).fillColor(Color.White).width(44).height(44).padding(12)
        .id('next').accessibilityText('下一部').onClick((): void => this.move(1))
      Divider().vertical(true).height(16).color('#40FFFFFF').hitTestBehavior(HitTestMode.None)
      Image($r('app.media.ticket')).colorFilter(iconColor(this.getUIContext(), this.turned ? amber : 0xFFFFFFFF))
        .width(44).height(44).padding(11).id('flip').accessibilityText(this.turned ? '翻回海报' : '查看票根')
        .onClick((): void => this.flip())
      Image($r('app.media.shuffle')).colorFilter(iconColor(this.getUIContext(), this.shuffled ? amber : 0xFFFFFFFF))
        .width(44).height(44).padding(12).id('shuffle').accessibilityText(this.shuffled ? '按顺序' : '随机')
        .onClick((): void => this.shuffle())
    }.borderRadius(24).padding({ left: 5, right: 5 }).id('playbackControls')
  }

  @Builder
  buttons() {
    if (supportsPlaybackGlass()) {
      // 自定义底栏的系统材质只在横向 Tabs 的底部 TabBar 内生效。
      Tabs({ barPosition: BarPosition.End }) {
        TabContent() {}.tabBar(this.transport)
      }.vertical(false).scrollable(false).barHeight(52, true).barOverlap(true).divider(null)
      .height(52).attributeModifier(new PlaybackMaterial(this.journal.motionReduced))
    } else {
      Row() { this.transport() }.borderRadius(24).attributeModifier(new MediaMaterial())
    }
  }

  build() {
    NavDestination() {
      Stack() {
        if (this.span > 0 && this.tall > 0 && this.order.length) {
          this.backdrop()
          // 舞台与字幕之外的底层空白承接层：与 stage 互为兄弟节点，子卡点击不会冒泡到这里。
          Row().width('100%').height('100%').id('screeningBlank').onClick((): void => this.toggleControls())
          Row() {
            if (this.landscape) {
              Row() { this.stage(); this.caption() }.width('100%').hitTestBehavior(HitTestMode.None).padding({
                left: this.journal.insets.left, right: this.journal.insets.right, bottom: this.playbackInset + 68 })
            } else {
              Column() { this.stage(); this.caption() }.width('100%').hitTestBehavior(HitTestMode.None).padding({
                left: this.journal.insets.left, right: this.journal.insets.right,
                top: this.journal.insets.top + 54, bottom: this.playbackInset + 136 })
            }
          }.width('100%').height('100%').hitTestBehavior(HitTestMode.None)

          if (this.controlsMounted) {
            Stack() {
              Row() {
                Image($r('sys.media.ohos_ic_public_close')).fillColor(Color.White).width(16).height(16)
                  .colorFilter(iconColor(this.getUIContext(), 0xFFFFFFFF))
              }.width(36).height(36).justifyContent(FlexAlign.Center).borderRadius(18).attributeModifier(new MediaMaterial())
            }.width(44).height(44).opacity(this.controlsAlpha)
            .id('closePlay').accessibilityText('退出放映').onClick((): void => this.journal.back())
            .position({ right: this.journal.insets.right + 14, top: this.journal.insets.top + 10 })

            if (this.landscape) {
              Row() {
                Row({ space: 18 }) { this.scrubber(); this.buttons() }
              }.width('100%').justifyContent(FlexAlign.Center).opacity(this.controlsAlpha)
              .hitTestBehavior(HitTestMode.None)
              .position({ bottom: this.playbackInset + 7 })
            } else {
              Column() {
                Column({ space: 12 }) {
                  Row() { this.scrubber() }.width('100%').justifyContent(FlexAlign.Center).hitTestBehavior(HitTestMode.None)
                  Row() { this.buttons() }.width('100%').justifyContent(FlexAlign.Center).hitTestBehavior(HitTestMode.None)
                }.hitTestBehavior(HitTestMode.None)
              }.width('100%').opacity(this.controlsAlpha).hitTestBehavior(HitTestMode.None)
              .position({ bottom: this.playbackInset + 12 })
            }
          }
        }
      }.width('100%').height('100%').backgroundColor(Color.Black)
      .onAreaChange((old: Area, area: Area): void => { this.windowWidth = Number(area.width); this.tall = Number(area.height) })
      .id('screening').focusable(true).defaultFocus(true).focusOnTouch(true)
    }.hideTitleBar(true).attributeModifier(new PageFocus(this.journal.openForms > 0))
    .onShown((): void => { this.show() }).onHidden((): void => this.leave())
    .onKeyEventDispatch((e: KeyEvent): boolean => this.handleKey(e))
    .onBackPressed((): boolean => { if (this.turned) { this.flip(); return true }; return false })
  }
}

@ComponentV2
struct ReelCard {
  @Require @Param film: Film
  @Require @Param radius: number
  @Require @Param delta: number
  @Require @Param cardWidth: number
  @Param reduced: boolean = false
  @Param turned: boolean = false
  @Local flipDeg: number = 0
  private flipAnimator?: AnimatorResult

  aboutToAppear(): void {
    this.flipDeg = this.turned ? 180 : 0
  }

  aboutToDisappear(): void {
    this.flipAnimator?.cancel()
    this.flipAnimator = undefined
  }

  @Monitor('turned')
  turn(): void {
    if (this.reduced) {
      this.flipAnimator?.cancel()
      this.flipAnimator = undefined
      this.flipDeg = this.turned ? 180 : 0
      return
    }
    if (this.flipAnimator) {
      this.flipAnimator.reverse()
      return
    }
    const animator = this.getUIContext().createAnimator({
      duration: 380, easing: 'ease-in-out', delay: 0, fill: 'forwards', direction: 'normal',
      iterations: 1, begin: this.flipDeg, end: this.turned ? 180 : 0
    })
    animator.onFrame = (angle: number): void => { this.flipDeg = angle }
    animator.onFinish = (): void => {
      this.flipDeg = this.turned ? 180 : 0
      this.flipAnimator = undefined
    }
    this.flipAnimator = animator
    animator.play()
  }

  @Computed
  get angle(): number {
    return this.flipDeg - (this.reduced ? 0 : Math.sign(this.delta) * 56 * this.blend)
  }

  @Computed
  get reverse(): boolean { return this.angle >= 90 }

  @Computed
  get distance(): number { return Math.abs(this.delta) }
  @Computed
  get blend(): number {
    const t = Math.min(1, this.distance)
    return t * t * (3 - 2 * t)
  }
  @Computed
  get factor(): number {
    return this.distance <= 1 ? 1 - .2 * this.blend : Math.max(.64, .80 - (this.distance - 1) * .035)
  }
  @Computed
  get shift(): number {
    const d = this.distance
    return Math.sign(this.delta) * this.cardWidth * (d <= 1 ? .72 * d * (1.4 - .4 * d) : .72 + (d - 1) * .30)
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      Stack() {
        if (this.reverse) {
          TicketReverse({ film: this.film, compact: this.cardWidth < 192 }).rotate({ y: 1, angle: 180 })
        } else {
          Poster({ film: this.film, posterWidth: this.cardWidth, corner: this.cardWidth * .05, lift: 0,
            pixels: this.distance < .5 ? 500 : 342 })
        }
        Row().width('100%').height('100%').backgroundColor(Color.Black).hitTestBehavior(HitTestMode.None)
          .opacity(Math.min(.66, this.blend * .28 + Math.max(0, this.distance - 1) * .1))
      }.width(this.cardWidth).height(this.cardWidth * 1.5).borderRadius(this.cardWidth * .05).clip(true)
      .border({ width: 1, color: '#22FFFFFF' })
      if (this.distance < 2.2) {
        Stack() {
          if (this.reverse) {
            Row().width('100%').height('100%').backgroundColor('#3B3430')
          } else {
            Poster({ film: this.film, posterWidth: this.cardWidth, corner: this.cardWidth * .05, lift: 0 })
          }
        }.width(this.cardWidth).height(this.cardWidth * 1.5).scale({ x: 1, y: -1 }).opacity(.16)
        .position({ top: this.cardWidth * 1.5 + 3 }).hitTestBehavior(HitTestMode.None).accessibilityLevel('no-hide-descendants')
      }
    }.width(this.cardWidth).height(this.cardWidth * 1.5).margin({ top: this.cardWidth * .027 })
    .rotate({ y: 1, angle: this.angle,
      perspective: -this.getUIContext().vp2px(this.cardWidth) / 24 })
    .scale({ x: this.factor, y: this.factor }).translate({ x: this.shift })
    .opacity(Math.min(1, Math.max(0, (this.radius - this.distance) / .85)))
  }
}

@ComponentV2
struct ProjectionFormats {
  @Require @Param film: Film

  @Computed
  get led(): boolean { return this.film.print.primaryLogo === 'format-cinity-led' }

  @Computed
  get merged(): boolean {
    const p = this.film.print
    return !!p.hallLogo && (p.primaryLogo === p.hallLogo || this.led && p.hallLogo === 'format-cinity')
  }

  @Computed
  get labels(): string[] {
    const p = this.film.print
    const parts: string[] = []
    if (p.dimension) { parts.push(p.dimension) }
    if (p.extra && !this.led) { parts.push(p.extra) }
    return parts
  }

  @Computed
  get sounds(): string[] {
    const hall = this.film.print.hallLogo
    const dolby = hall?.startsWith('format-dolby-cinema') || hall === 'format-dolby-vision-atmos'
    return this.film.print.soundLogos.filter((logo: string): boolean =>
      logo !== hall && !(dolby && logo.startsWith('format-dolby-atmos')))
  }

  build() {
    Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Center, space: { main: LengthMetrics.vp(4), cross: LengthMetrics.vp(4) } }) {
      if (this.film.print.primaryLogo) {
        PrintBadge({ caption: this.film.record.format, logoName: this.film.print.primaryLogo, onBlack: true,
          suffix: this.led ? '' : (this.merged ? this.film.print.variant : this.film.print.extra) ?? '' })
        if (this.film.print.dimension) { PrintBadge({ caption: this.film.print.dimension, onBlack: true }) }
      } else if (this.labels.length) {
        PrintBadge({ caption: this.labels.join(' '), onBlack: true })
      } else if (!this.film.print.soundLogos.length) {
        PrintBadge({ caption: this.film.record.format, onBlack: true })
      }
      ForEach(this.sounds, (logo: string) => {
        PrintBadge({ caption: this.film.record.format, logoName: logo, onBlack: true })
      }, (logo: string): string => logo)
      if (!this.merged && this.film.record.special && !this.labels.includes(this.film.record.special)) {
        PrintBadge({ caption: this.film.record.special, logoName: this.film.print.hallLogo,
          onBlack: true, suffix: this.film.print.variant ?? '' })
      }
    }.width('100%')
  }
}

@ComponentV2
struct TicketReverse {
  @Require @Param film: Film
  @Param compact: boolean = false

  @Builder
  field(label: string, val: string) {
    if (val.length > 0) {
      Column({ space: 1 }) {
        Text(label).fontColor('#99FFFFFF').fontSize(10)
        if (label === '特效厅' || label === '制式') {
          TicketTags({ film: this.film, hall: label === '特效厅', onBlack: true })
        } else {
          Text(val).fontColor('#EBFFFFFF').fontSize(13).lineHeight(17)
            .fontFamily(label === '日期' || label === '票价' ? mono : 'HarmonyOS Sans')
            .maxLines(label === '备注' ? 4 : 2).textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }.width('100%').alignItems(HorizontalAlign.Start)
      .accessibilityGroup(true).accessibilityText(label + '，' +
        (label === '日期' ? this.film.spokenDate : label === '票价' ? this.film.spokenPrice : val))
    }
  }

  build() {
    Column({ space: this.compact ? 5 : 8 }) {
      Row({ space: 6 }) {
        Text(screeningCaption(this.film)).fontColor(amber).fontWeight(FontWeight.Bold).letterSpacing(.6)
          .minFontSize(7).maxFontSize(10.5).lineHeight(13).layoutWeight(1).maxLines(1)
        Image($r('app.media.refresh')).width(14).height(14).colorFilter(iconColor(this.getUIContext(), 0xFFFFFFFF))
          .opacity(.55).accessibilityLevel('no')
      }.width('100%')
      Text(this.film.record.title).minFontSize(12).maxFontSize(this.compact ? 16 : 19).fontWeight(FontWeight.Bolder)
        .fontColor(Color.White).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
      if (this.film.posterCaption) {
        Text(this.film.posterCaption).fontColor('#8CFFFFFF').fontSize(11).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      Row().width(28).height(1.5).backgroundColor(amber).opacity(.75)
      Scroll() {
        Column({ space: 8 }) {
          this.field('日期', this.film.fullDate)
          this.field('影院', this.film.record.cinema)
          this.field('场次', this.film.placeLine)
          this.field('特效厅', this.film.record.special ?? '')
          this.field('制式', this.film.record.format)
          if (this.film.record.price !== null) { this.field('票价', this.film.priceLabel) }
          this.field('备注', this.film.record.note ?? '')
          ForEach(this.film.record.customFields ?? [], (field: RecordCustomField) => {
            Column({ space: 1 }) {
              Text(field.name).fontColor('#99FFFFFF').fontSize(10)
              Text(field.value).fontColor('#EBFFFFFF').fontSize(13).lineHeight(17)
            }.width('100%').alignItems(HorizontalAlign.Start)
            .accessibilityGroup(true).accessibilityText(field.name + '，' + field.value)
          }, (field: RecordCustomField, i: number): string => i + JSON.stringify(field))
        }.width('100%').alignItems(HorizontalAlign.Start)
      }.width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off)
      Perforation().height(1).width('100%')
      Row() {
        Column({ space: 3 }) {
          Barcode({ digits: this.film.ticketNumber, bright: true }).width('100%').height(this.compact ? 16 : 22)
          Text(this.film.ticketNumber).fontSize(9).lineHeight(11).letterSpacing(1.4).fontFamily(mono).fontColor('#99FFFFFF').maxLines(1)
        }.width('58%').alignItems(HorizontalAlign.Start)
        Text('轻点翻回').fontColor('#8CFFFFFF').fontSize(10).maxLines(1)
      }.alignItems(VerticalAlign.Bottom).width('100%').justifyContent(FlexAlign.SpaceBetween)
    }.alignItems(HorizontalAlign.Start).width('100%').height('100%').padding(this.compact ? 12 : 18)
    .backgroundColor('#1C1917').id('ticketBack')
  }
}
