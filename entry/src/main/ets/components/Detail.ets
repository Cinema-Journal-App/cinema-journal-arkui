import { Film } from '../model/Library'
import { Journal } from '../model/Journal'
import { TicketFlight } from './TicketMotion'
import { FilmSection } from './FilmSection'
import { CoverImage, Poster } from './Poster'
import { ArchivedTicket } from './TicketImage'
import { TicketStub } from './Ticket'
import { iconColor, confirmDelete, floatingTitle, ink, muted, paper, paperTint, themeColor } from './Design'
import { DetailActions } from './DetailActions'

@ComponentV2
struct DetailPage {
  @Require @Param film: Film
  @Require @Param journal: Journal
  @Param wide: boolean = false
  @Param lifted: boolean = false
  @Param folded: boolean = false
  @Event pull: (distance: number, ended: boolean) => void = (): void => {}
  @Local backdropOpacity: number = 1
  private scroller: Scroller = new Scroller()
  private startX: number = 0
  private startY: number = 0
  private pullable: boolean = false

  private drag(event: TouchEvent): void {
    const finger = event.changedTouches[0]
    if (!finger) { return }
    if (event.type === TouchType.Down) {
      this.startX = finger.windowX
      this.startY = finger.windowY
      this.pullable = (this.scroller.currentOffset()?.yOffset ?? 0) <= 0
    } else if (this.pullable) {
      const dy = finger.windowY - this.startY
      const vertical = dy > 1.5 * Math.abs(finger.windowX - this.startX)
      const ended = event.type === TouchType.Up || event.type === TouchType.Cancel
      this.pull(event.type !== TouchType.Cancel && vertical ? dy : 0, ended)
      if (ended) { this.pullable = false }
    }
  }

  @Builder
  info() {
    Column() {
      Text(this.film.record.title).fontWeight(FontWeight.Bold).fontSize(this.wide ? 34 : 26).fontColor(ink)
        .lineHeight(this.wide ? 41 : 33).textAlign(this.wide ? TextAlign.Start : TextAlign.Center).id('title-' + this.film.record.id)
      if (this.film.posterCaption) {
        Text(this.film.posterCaption).fontColor(muted).fontSize(13).margin({ top: 7 }).textAlign(this.wide ? TextAlign.Start : TextAlign.Center)
      }
      Column() { TicketStub({ film: this.film }) }.width('100%').margin({ top: 26 })
        .scale({ x: 1, y: this.folded ? .32 : 1, centerY: 0 })
        .rotate({ x: 1, centerY: 0, angle: this.folded ? -62 : 0 }).opacity(this.folded ? 0 : 1)
      ArchivedTicket({ recordId: this.film.record.id, revision: this.journal.photoRevision })
      FilmSection({ journal: this.journal, film: this.film }).margin({ top: 18 })
      Row({ space: 7 }) {
        Image($r('app.media.remove')).width(18).height(18).colorFilter(iconColor(this.getUIContext(), $r('app.color.remove')))
        Text('删除这条记录').fontSize(15).fontColor('#D84536')
      }.height(48).margin({ top: 24 }).id('delete-' + this.film.record.id)
      .onClick((): void => confirmDelete(this.getUIContext(), this.journal, this.film))
    }.width('100%').constraintSize({ maxWidth: 520 }).alignItems(this.wide ? HorizontalAlign.Start : HorizontalAlign.Center)
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Stack() {
        if (this.film.poster?.poster) {
          CoverImage({ path: this.film.poster?.poster ?? '', pixels: 500, backdrop: true })
            .scale({ x: 1.2, y: 1.2 }).blur(this.getUIContext().vp2px(54))
        }
      }.width('100%').height(560).position({ x: 0, y: 0 }).clip(true)
      .linearGradient({ angle: 180, colors: [[this.film.topColor, 0], [this.film.bottomColor, 1]] })
      .opacity(this.backdropOpacity * ((themeColor(this.getUIContext(), ink) & 255) > 128 ? 0.7 : 0.5))
      .hitTestBehavior(HitTestMode.None)
      Row().width('100%').height(560).position({ x: 0, y: 0 }).hitTestBehavior(HitTestMode.None)
        .linearGradient({ angle: 180, colors: [
          [paperTint(this.getUIContext(), '85'), 0], [paperTint(this.getUIContext(), '00'), .16],
          [paperTint(this.getUIContext(), '4D'), .55], [paperTint(this.getUIContext(), 'FF'), 1]
        ] })
      Scroll(this.scroller) {
        if (this.wide) {
          Row({ space: 48 }) {
            Poster({ film: this.film, posterWidth: 320, corner: 15, lift: 23, pixels: 500 }).opacity(this.lifted ? 0 : 1)
              .id('detailPoster-' + this.film.record.id).onClick((): void => this.journal.pickPoster(this.film.record.title))
            Column() { this.info() }.layoutWeight(1).constraintSize({ maxWidth: 520 })
          }.width('100%').constraintSize({ maxWidth: 1000 }).alignItems(VerticalAlign.Top)
          .justifyContent(FlexAlign.Center).padding({ left: this.journal.insets.left + 32, right: this.journal.insets.right + 32,
            top: this.journal.insets.top + 72, bottom: this.journal.insets.bottom + 38 })
        } else {
          Column({ space: 26 }) {
            Poster({ film: this.film, posterWidth: 210, corner: 13, lift: 24, pixels: 500 }).opacity(this.lifted ? 0 : 1)
              .id('detailPoster-' + this.film.record.id).onClick((): void => this.journal.pickPoster(this.film.record.title))
            this.info()
          }.width('100%').padding({ left: this.journal.insets.left + 20, right: this.journal.insets.right + 20,
            top: this.journal.insets.top + 72, bottom: this.journal.insets.bottom + 38 })
        }
      }.id('detailScroll-' + this.film.record.id).scrollBar(BarState.Off).align(Alignment.Top).width('100%').height('100%')
      .onDidScroll((): void => {
        const y = this.scroller.currentOffset()?.yOffset ?? 0
        this.backdropOpacity = 1 - 0.75 * Math.min(1, Math.max(0, y / 192))
      })
      .onTouch((event: TouchEvent): void => this.drag(event))
      Row().width('100%').height(this.journal.insets.top + 76).position({ top: 0 })
        .linearGradient({ angle: 180, colors: [
          [paperTint(this.getUIContext(), 'FF'), 0], [paperTint(this.getUIContext(), 'F5'), .58],
          [paperTint(this.getUIContext(), '00'), 1]
        ] }).opacity((1 - this.backdropOpacity) / .75).hitTestBehavior(HitTestMode.None)
    }.width('100%').height('100%').backgroundColor(paper)
  }
}

@ComponentV2
export struct Detail {
  @Require @Param journal: Journal
  @Local positionIndex: number = 0
  @Local wide: boolean = false

  @Local flight?: TicketFlight
  @Local landed: boolean = false
  @Local visible: boolean = false
  @Local folded: boolean = false
  @Local closing: boolean = false
  @Local offsetY: number = 0
  private started: boolean = false
  private appearTimer: number = -1

  aboutToAppear(): void { this.focusSelection() }

  private release(): void {
    this.journal.lifting = ''
    this.journal.tearing = ''
    this.flight = undefined
  }

  private lift(): void {
    if (this.journal.reduced) { return }
    this.flight = TicketFlight.match(this.getUIContext(), this.journal.origin, this.journal.pages[this.positionIndex])
    this.journal.lifting = this.flight?.marker ?? ''
  }

  private enter(): void {
    if (this.started || this.closing) { return }
    this.started = true
    this.appearTimer = setTimeout((): void => {
      this.lift()
      this.folded = !!this.flight && this.journal.tickets && ['wall-', 'found-', 'visits-'].includes(this.journal.origin)
      if (!this.flight) { this.reveal() }
    }, 0)
  }

  private reveal(): void {
    const ui = this.getUIContext()
    const tear = this.folded
    if (tear) {
      ui.animateTo({ duration: 430, curve: Curve.FastOutSlowIn }, (): void => {
        this.journal.tearing = this.journal.lifting
      })
      ui.animateTo({ duration: 470, delay: 185, curve: Curve.LinearOutSlowIn }, (): void => { this.folded = false })
    }
    ui.animateTo({ duration: this.flight ? 360 : 270, delay: tear ? 180 : 0, curve: Curve.EaseOut },
      (): void => { this.visible = true })
    ui.animateTo({ duration: tear ? 680 : 610, curve: Curve.EaseOut, onFinish: (): void => {
      if (!this.closing) { this.release() }
    } }, (): void => { this.landed = true })
  }

  private dismiss(): void {
    if (this.closing || this.journal.busy) { return }
    clearTimeout(this.appearTimer)
    this.closing = true
    if (!this.flight) {
      this.lift()
      if (this.flight) { return }
    }
    this.exitDetail()
  }

  private exitDetail(): void {
    const ui = this.getUIContext()
    const matched = !!this.flight
    ui.animateTo({ duration: matched ? 340 : 270, curve: Curve.EaseOut, onFinish: (): void => {
      if (!matched) { this.journal.routes.pop(false) }
    } }, (): void => { this.visible = false })
    if (matched) {
      ui.animateTo({ duration: 450, curve: Curve.EaseInOut, onFinish: (): void => {
        this.journal.routes.pop(false)
      } }, (): void => { this.landed = false })
    }
  }

  private trackPull(distance: number, ended: boolean): void {
    if (this.closing) { return }
    if (!ended) {
      if (!this.journal.reduced) { this.offsetY = distance * .7 }
    } else if (distance > 96) {
      this.dismiss()
    } else if (this.offsetY > 0) {
      this.getUIContext().animateTo({ duration: 180, curve: Curve.EaseOut }, (): void => { this.offsetY = 0 })
    }
  }

  @Monitor('journal.pages')
  focusSelection(): void {
    this.positionIndex = Math.max(0, this.journal.pages.findIndex((f: Film): boolean => f.record.id === this.journal.selected))
  }

  @Builder
  actions() {
    Column() {
      if (this.journal.pages.length > 0) {
        DetailActions({
          positionNumber: this.positionIndex + 1, total: this.journal.pages.length, reduced: this.journal.reduced,
          goBack: (): void => this.dismiss(),
          playFrom: (): void => this.journal.play(0, this.journal.selected),
          share: (): void => this.journal.share(this.journal.selected),
          edit: (): void => this.journal.edit(this.journal.pages[this.positionIndex])
        })
      }
    }.width('100%').padding(this.journal.insets.topAndSides).enabled(!this.closing)
    .opacity(this.visible ? 1 - Math.min(.42, this.offsetY / 520) : 0).translate({ y: this.offsetY })
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.TopStart }) {
        Stack({ alignContent: Alignment.Top }) {
          if (this.journal.pages.length > 0) {
            Swiper() {
              Repeat<Film>(this.journal.pages).each((page: RepeatItem<Film>) => {
                DetailPage({ journal: this.journal, film: page.item, wide: this.wide, folded: this.folded,
                  lifted: this.flight?.film.record.id === page.item.record.id,
                  pull: (dy: number, ended: boolean): void => this.trackPull(dy, ended) })
              }).key((film: Film): string => film.record.id).virtualScroll()
            }.width('100%').height('100%').loop(false).indicator(false).cachedCount(1)
            .index(this.positionIndex).id('details')
            .onChange((index: number): void => {
              this.positionIndex = index
              this.journal.selected = this.journal.pages[index]?.record.id ?? ''
              if (this.flight && this.flight.film.record.id !== this.journal.selected) { this.release() }
            })
          }
        }.width('100%').height('100%').backgroundColor(paper)
        .opacity(this.visible ? 1 - Math.min(.42, this.offsetY / 520) : 0).translate({ y: this.offsetY })
        if (this.flight) {
          Poster({ film: this.flight.film, posterWidth: this.flight.width, posterHeight: this.flight.height,
            corner: this.wide ? 15 : 13, lift: 18 })
            .position({ x: this.flight.x, y: this.flight.y })
            .scale({ x: this.landed ? 1 : this.flight.scaleX, y: this.landed ? 1 : this.flight.scaleY })
            .translate({ x: this.landed ? 0 : this.flight.dx, y: this.landed ? 0 : this.flight.dy })
            .hitTestBehavior(HitTestMode.None).accessibilityLevel('no-hide-descendants')
            .onAreaChange((before: Area, area: Area): void => {
              if (Number(before.width) > 0 || Number(area.width) <= 0) { return }
              if (this.closing) { this.exitDetail() } else { this.reveal() }
            })
        }
      }.width('100%').height('100%').id('detailStage').enabled(!this.closing)
      .onAreaChange((oldArea: Area, area: Area): void => { this.wide = Number(area.width) >= 768 })
    }.title({ builder: this.actions, height: this.journal.insets.top + 60 }, floatingTitle).hideBackButton(true).mode(NavDestinationMode.DIALOG).backgroundColor(Color.Transparent)
    .onShown((): void => this.enter()).onBackPressed((): boolean => { this.dismiss(); return true })
    .onWillDisappear((): void => {
      clearTimeout(this.appearTimer)
      this.release()
      if (!this.journal.scoped) { this.journal.anchor = this.journal.selected }
      this.journal.pages = []
    })
  }
}
