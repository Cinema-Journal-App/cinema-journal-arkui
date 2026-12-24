import { common } from '@kit.AbilityKit'
import { LengthMetrics, window } from '@kit.ArkUI'
import { KeyCode } from '@kit.InputKit'
import { styleBars } from '../model/WindowLayout'
import { Journal } from '../model/Journal'
import { Film } from '../model/Library'
import { amber, iconColor, mono, paper, themeColor } from './Design'
import { Poster, CoverImage, PrintBadge } from './Poster'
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
  @Local dragging: boolean = false
  @Local windowWidth: number = 0
  @Local tall: number = 0
  @Local captionHeight: number = 0
  private win?: window.Window
  private showing: boolean = false
  private nextFilm: number = -1
  private hide: number = -1

  aboutToAppear(): void {
    this.playing = !this.journal.reading
    this.shuffled = this.journal.shuffle
    this.order = this.shuffled ? shuffleFilms(this.journal.reel) : this.journal.reel
    this.current = this.shuffled ? 0 : this.journal.reelStart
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
    } catch {
      this.journal.problem = '暂时无法设置放映窗口'
    }
    if (this.showing) { this.activeChanged() }
  }

  private leave(): void {
    if (!this.showing) { return }
    this.showing = false
    try { this.win?.off('windowEvent', this.windowEvent) }
    catch { console.warn('放映窗口已关闭') }
    this.activeChanged()
  }

  aboutToDisappear(): void {
    this.leave()
    this.journal.reel = []
  }

  @Monitor('journal.reading')
  readerChanged(): void {
    if (this.journal.reading) { this.playing = false }
    this.restart()
  }

  @Monitor('journal.foreground')
  activeChanged(): void {
    const active = this.journal.foreground && this.showing
    this.dragging = false
    this.positionIndex = this.current
    this.visible = true
    this.restart()
    this.windowMode(active)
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
    return this.journal.foreground && this.showing && this.playing && !this.turned && !this.dragging
  }

  private controls(): void {
    clearTimeout(this.hide)
    this.visible = true
    if (this.advancing() && !this.journal.reading) { this.hide = setTimeout((): void => { this.visible = false }, 3500) }
  }

  private restart(user: boolean = true): void {
    clearTimeout(this.nextFilm)
    if (user) { this.controls() }
    if (this.advancing() && this.order.length > 1) {
      this.nextFilm = setTimeout((): void => { this.move(1, false) }, 6000)
    }
  }

  private jump(index: number, user: boolean = true): void {
    this.turned = false
    this.dragging = false
    this.current = Math.round(Math.max(0, Math.min(this.order.length - 1, index)))
    this.positionIndex = this.current
    this.restart(user)
  }

  private move(delta: number, user: boolean = true): void {
    this.jump((this.current + delta + this.order.length) % this.order.length, user)
  }

  private shuffle(): void {
    const film = this.order[this.current]
    this.shuffled = !this.shuffled
    this.order = this.shuffled ? shuffleFilms(this.journal.reel, film) : this.journal.reel
    this.jump(this.shuffled ? 0 : this.order.indexOf(film))
  }

  private toggle(): void {
    this.playing = !this.playing
    if (this.playing) { this.turned = false }
    this.restart()
  }

  private flip(): void {
    this.turned = !this.turned
    this.restart()
  }

  private drag(position: number): void {
    if (!this.dragging) {
      this.dragging = true
      this.turned = false
      this.restart()
    }
    this.positionIndex = Math.min(this.order.length - 1, Math.max(0, position))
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
  get centerIndex(): number { return Math.round(this.positionIndex) }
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
  stage() {
    Stack({ alignContent: Alignment.Top }) {
      Repeat<number>(this.visibleCards).each((i: RepeatItem<number>) => {
        ReelCard({ film: this.order[i.item], cardWidth: this.cover, radius: this.radius, delta: i.item - this.positionIndex,
          turned: i.item === this.current && this.turned, moving: this.dragging, reduced: this.journal.reduced })
          .zIndex(10 - Math.abs(i.item - this.positionIndex)).id('cover-' + this.order[i.item].record.id)
          .onClick((): void => { if (i.item === this.current) { this.flip() } else { this.jump(i.item) } })
      }).key((i: number): string => this.order[i].record.id)
      Row().width('100%').height(this.cover * .38).position({ bottom: 0 }).zIndex(12)
        .linearGradient({ angle: 180, colors: [['#00080605', 0], ['#080605', 1]] }).hitTestBehavior(HitTestMode.None)
    }.width(this.landscape ? this.span * .58 : this.span).height(this.cover * 1.89)
    .clip(true).id('stage').gesture(PanGesture({ direction: PanDirection.Horizontal, distance: 8 })
      .onActionStart((): void => this.drag(this.current))
      .onActionUpdate((e: GestureEvent): void => this.drag(this.current - e.offsetX / (this.cover * .72)))
      .onActionEnd((): void => this.jump(this.positionIndex))
      .onActionCancel((): void => this.jump(this.current)))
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
  }

  get railWidth(): number { return this.landscape ? 176 : Math.max(22, Math.min(274, this.span - 38)) }

  @Builder
  scrubber() {
    if (this.order.length > 1) {
      Stack() {
        Row().height(3).width('calc(100% - 22vp)').borderRadius(2).backgroundColor('#39FFFFFF')
        Row().width(22).height(5).backgroundColor(amber).borderRadius(3)
          .position({ top: 17.5, left: (this.railWidth - 22) * this.positionIndex / (this.order.length - 1) })
        Slider({ value: this.positionIndex, min: 0, max: this.order.length - 1, step: .01, style: SliderStyle.OutSet })
          .width('100%').height(40).blockColor(Color.Transparent).selectedColor(Color.Transparent)
          .blockSize({ width: 22, height: 22 }).trackThickness(3).trackColor(Color.Transparent)
          .id('scrubber').accessibilityText('放映进度，第' + (this.centerIndex + 1) + ' 部，共' + this.order.length + ' 部')
          .onChange((n: number, mode: SliderChangeMode): void => {
            if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) { this.jump(n) }
            else { this.drag(n) }
          })
      }.width(this.railWidth).height(40)
    }
  }

  @Builder
  buttons() {
    Row({ space: 1 }) {
      Image($r('app.media.advance')).fillColor(Color.White).width(42).height(42).padding(12).rotate({ angle: 180 })
        .id('previous').accessibilityText('上一部').onClick((): void => this.move(-1))
      Image(this.playing ? $r('app.media.pause') : $r('app.media.play')).fillColor(Color.White)
        .width(42).height(42).padding(12).id('pause').accessibilityText(this.playing ? '暂停' : '播放')
        .onClick((): void => this.toggle())
      Image($r('app.media.advance')).fillColor(Color.White).width(42).height(42).padding(12)
        .id('next').accessibilityText('下一部').onClick((): void => this.move(1))
      Divider().vertical(true).height(16).color('#47FFFFFF')
      Image($r('app.media.ticket')).colorFilter(iconColor(this.getUIContext(), this.turned ? amber : 0xFFFFFFFF))
        .width(42).height(42).padding(11).id('flip').accessibilityText(this.turned ? '翻回海报' : '查看票根')
        .onClick((): void => this.flip())
      Image($r('app.media.shuffle')).colorFilter(iconColor(this.getUIContext(), this.shuffled ? amber : 0xFFFFFFFF))
        .width(42).height(42).padding(12).id('shuffle').accessibilityText(this.shuffled ? '按顺序' : '随机')
        .onClick((): void => this.shuffle())
    }.backgroundColor('#29FFFFFF').borderRadius(24).padding({ left: 5, right: 5 })
    .border({ color: '#1FFFFFFF', width: 0.7 })
  }

  build() {
    NavDestination() {
      Stack() {
        if (this.span > 0 && this.tall > 0 && this.order.length) {
          Row().width('100%').height('100%').linearGradient({ angle: 180, colors: [
            ['#3A' + this.film.topColor.slice(1), 0], ['#64' + this.film.topColor.slice(1), .36], ['#080605', .59], ['#000000', 1]
          ] })
          if (this.film.poster?.poster) {
            CoverImage({ path: this.film.poster?.poster ?? '', pixels: 342, backdrop: true })
              .blur(this.getUIContext().vp2px(60)).opacity(.26)
          }
          Row().width('100%').height('100%').linearGradient({ angle: 180, colors: [
            ['#59000000', 0], ['#00080605', .33], ['#080605', .67], ['#000000', 1]
          ] }).hitTestBehavior(HitTestMode.None)
          if (this.landscape) {
            Row() { this.stage(); this.caption() }.width('100%').padding({
              left: this.journal.insets.left, right: this.journal.insets.right, bottom: this.playbackInset + 52 })
          } else {
            Column() { this.stage(); this.caption() }.width('100%').padding({
              left: this.journal.insets.left, right: this.journal.insets.right,
              top: this.journal.insets.top + 54, bottom: this.playbackInset + 96 })
          }
          if (this.visible) {
            Image($r('sys.media.ohos_ic_public_close')).fillColor(Color.White).width(40).height(40).padding(12)
              .backgroundColor('#26FFFFFF').borderRadius(20).position({ right: this.journal.insets.right + 19, top: this.journal.insets.top + 13 })
              .id('closePlay').accessibilityText('退出放映').onClick((): void => this.journal.back())
            if (this.landscape) {
              Row({ space: 18 }) { this.scrubber(); this.buttons() }.width('100%').justifyContent(FlexAlign.Center)
                .padding(this.journal.insets.sides).position({ bottom: this.playbackInset + 7 })
            } else {
              Column() { this.scrubber(); this.buttons() }.width('100%')
                .padding(this.journal.insets.sides).position({ bottom: this.playbackInset + 7 })
            }
          }
        }
      }.width('100%').height('100%').backgroundColor(Color.Black)
      .onAreaChange((old: Area, area: Area): void => { this.windowWidth = Number(area.width); this.tall = Number(area.height) })
      .onClick((): void => this.controls()).id('screening').focusable(true).defaultFocus(true)
      .onKeyEventDispatch((e: KeyEvent): boolean => this.handleKey(e))
    }.hideTitleBar(true).onShown((): void => { this.show() }).onHidden((): void => this.leave())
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
  @Param moving: boolean = false
  @Param turned: boolean = false
  @Local reverse: boolean = false
  private flipTimer: number = -1

  aboutToAppear(): void { this.reverse = this.turned }
  aboutToDisappear(): void { clearTimeout(this.flipTimer) }

  @Monitor('turned')
  turn(): void {
    clearTimeout(this.flipTimer)
    if (this.reduced) { this.reverse = this.turned }
    else { this.flipTimer = setTimeout((): void => { this.reverse = this.turned }, 200) }
  }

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
          TicketReverse({ film: this.film, compact: this.cardWidth < 192 }).rotate({ y: 1, angle: this.reduced ? 0 : 180 })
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
    .rotate({ y: 1, angle: this.reduced ? 0 : -Math.sign(this.delta) * 56 * this.blend + (this.turned ? 180 : 0),
      perspective: -this.getUIContext().vp2px(this.cardWidth) / 24 })
    .scale({ x: this.factor, y: this.factor }).translate({ x: this.shift })
    .opacity(Math.min(1, Math.max(0, (this.radius - this.distance) / .85)))
    .animation({ duration: this.reduced || this.moving ? 0 : 400, curve: Curve.EaseInOut })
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
