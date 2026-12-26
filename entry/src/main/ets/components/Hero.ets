import { Film, Feature, spokenSummary } from '../model/Library'
import { Journal } from '../model/Journal'
import { iconColor, amber, mono, serif } from './Design'
import { CompactTags, CoverImage, Poster } from './Poster'

@ComponentV2
struct Cover {
  @Require @Param journal: Journal
  @Require @Param film: Film
  @Require @Param slide: Feature
  @Param wide: boolean = false
  @Param compact: boolean = false

  build() {
    Stack({ alignContent: Alignment.TopEnd }) {
      if (this.film.poster?.poster) {
        CoverImage({ path: this.film.poster?.poster ?? '', backdrop: true }).scale({ x: 1.25, y: 1.25 })
        Row().width('100%').height('100%').linearGradient({ angle: 135, colors: [
          ['#CC000000', 0], ['#87000000', 0.5], ['#66000000', 1]
        ] }).hitTestBehavior(HitTestMode.None)
      }
      Row({ space: this.wide ? 28 : 14 }) {
        Poster({ film: this.film, posterWidth: this.wide ? 176 : 100, lift: 15, pixels: this.wide ? 500 : 342 })
          .id('hero-' + this.film.record.id).opacity(this.journal.lifting === 'hero-' + this.film.record.id ? 0 : 1)
        Column({ space: 7 }) {
          Row({ space: 6 }) {
            Image($r('app.media.ticket')).width(15).height(15).colorFilter(iconColor(this.getUIContext(), amber))
            Text(this.slide.caption).fontColor(amber).fontSize(this.wide ? 13 : 11).fontWeight(FontWeight.Bold)
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
            if (!this.wide && !this.compact) {
              Text('第 ' + this.film.ordinal + ' 部').fontSize(10).fontColor('#BFFFFFFF').fontFamily(mono)
            }
          }.width('100%')
          Text(this.film.record.title).fontWeight(FontWeight.Bold).fontSize(this.wide ? 32 : 20)
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor(Color.White)
          Text(this.film.fullDate + (this.film.record.cinema ? ' · ' + this.film.record.cinema : ''))
            .fontSize(this.wide ? 15 : 12).fontColor('#DFFFFFFF').maxLines(this.wide || this.compact ? 2 : 1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.slide.label === '观影随笔' && this.film.record.note) {
            Text('“' + this.film.record.note + '”').fontColor('#C0FFFFFF').fontSize(this.wide ? 13 : 11)
              .maxLines(this.wide ? 2 : 1).textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          CompactTags({ film: this.film, onBlack: true })
        }.alignItems(HorizontalAlign.Start).layoutWeight(1).padding({ bottom: this.wide ? 20 : 0 })
      }.width('100%').height('100%').alignItems(this.wide ? VerticalAlign.Bottom : VerticalAlign.Center)
      .padding({ left: this.wide ? 28 : 16, right: this.wide ? 28 : 16,
        top: this.wide ? 28 : 16, bottom: this.wide ? 28 : 42 })
      .linearGradient({ angle: 180, colors: [['#00000000', 0.42], ['#77000000', 1]] })
      if (this.wide) {
        Column() {
          Row({ space: 5 }) {
            Text('第').fontColor('#B8FFFFFF').fontSize(11).margin({ bottom: 8 })
            Text(this.film.ordinal.toString()).fontColor('#E6FFFFFF').fontSize(52).lineHeight(54).fontFamily(serif)
            Text('部').fontColor('#B8FFFFFF').fontSize(11).margin({ bottom: 8 })
          }.alignItems(VerticalAlign.Bottom)
          Text(this.film.viewingYear + ' 年第 ' + this.film.yearOrdinal + ' 部').fontColor('#B3FFFFFF').fontSize(12)
        }.alignItems(HorizontalAlign.End).margin(24)
      }
    }.linearGradient({ angle: 140, colors: [[this.film.topColor, 0], [this.film.bottomColor, 1]] })
    .width('100%').height('100%').clip(true).id('featured-' + this.film.record.id)
    .accessibilityGroup(true).accessibilityText(this.slide.caption + '，' + spokenSummary(this.film))
    .onClick((): void => { this.journal.open(this.film, undefined, 'hero-', 'home') })
  }
}

@ComponentV2
export struct Hero {
  @Require @Param journal: Journal
  @Param wide: boolean = false
  @Param typeScale: number = 1
  @Param compact: boolean = false
  @Local current: number = 0
  @Local pressing: boolean = false
  @Local visible: boolean = true
  @Local holdIndex: number = -1
  private carousel: SwiperController = new SwiperController()
  @Local elapsed: number = 0

  @Computed
  get covered(): boolean {
    return !this.journal.foreground || !this.visible || this.journal.overlayCover ||
      !!this.journal.activeRoute || this.journal.pages.length > 0 || this.journal.reading
  }

  @Computed
  get advancing(): boolean {
    return this.journal.library.featured.length > 1 && !this.journal.motionReduced && !this.journal.reading &&
      !this.pressing && this.visible && this.journal.foreground && !this.journal.pages.length &&
      !this.journal.overlayCover && !this.journal.activeRoute
  }

  @Monitor('covered')
  holdOnCover(): void {
    if (this.covered) {
      if (this.holdIndex < 0) { this.holdIndex = this.current }
      return
    }
    if (this.holdIndex >= 0) {
      const count = this.journal.library.featured.length
      const target = count > 0 ? Math.min(this.holdIndex, count - 1) : 0
      this.holdIndex = -1
      if (target !== this.current) { this.carousel.changeIndex(target, !this.journal.motionReduced) }
      else { this.updateTimer() }
    }
  }

  @Monitor('advancing', 'current')
  updateTimer(): void {
    this.elapsed = 0
    if (this.advancing) {
      this.getUIContext().animateTo({ duration: 7000, curve: Curve.Linear }, (): void => { this.elapsed = 1 })
    }
  }

  @Monitor('journal.seed')
  restart(): void {
    this.holdIndex = -1
    this.current = 0
    this.carousel.changeIndex(0, false)
    this.updateTimer()
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Swiper(this.carousel) {
        Repeat<Feature>(this.journal.library.featured)
          .each((row: RepeatItem<Feature>) => {
            Cover({ journal: this.journal, film: this.journal.byId.get(row.item.id)!, slide: row.item, wide: this.wide, compact: this.compact })
          }).key((item: Feature): string => item.id)
      }.indicator(false).loop(this.journal.library.featured.length > 1).interval(7000)
      .autoPlay(this.advancing)
      .onAppear((): void => this.updateTimer())
      .onChange((index: number): void => { this.current = index })
      .onTouch((event: TouchEvent): void => {
        this.pressing = event.type === TouchType.Down || event.type === TouchType.Move
      }).onVisibleAreaChange([0.25], (visible: boolean): void => { this.visible = visible })
      if (this.journal.library.featured.length > 1 || this.journal.library.canShuffle) {
        Row() {
          Repeat<Feature>(this.journal.library.featured)
            .each((slide: RepeatItem<Feature>) => {
              Stack() {
                Stack({ alignContent: Alignment.Start }) {
                  if (slide.index === this.current) {
                    Row().width(27 * (this.advancing ? this.elapsed : 1)).height(6)
                      .backgroundColor(Color.White).borderRadius(6)
                  }
                }.width(slide.index === this.current ? 27 : 6).height(6)
                .backgroundColor(slide.index === this.current ? '#50FFFFFF' : '#77FFFFFF').borderRadius(6).clip(true)
              }.width(slide.index === this.current ? 33 : 15).height(28)
                .accessibilityText('推荐' + (slide.index! + 1) + '，' + slide.item.caption)
                .accessibilitySelected(slide.index === this.current)
                .onClick((): void => { this.carousel.changeIndex(slide.index!, !this.journal.motionReduced) })
            }).key((item: Feature): string => item.id)
          if (this.journal.library.canShuffle) {
            Divider().vertical(true).color('#60FFFFFF').height(11).margin({ left: 3 })
            Image($r('app.media.refresh')).objectFit(ImageFit.Contain).colorFilter(iconColor(this.getUIContext(), $r("app.color.white")))
              .width(26).height(28).padding(6).accessibilityText('换一批')
              .onClick((): void => { this.journal.refresh(true) })
          }
        }.height(28).padding({ left: 9, right: this.journal.library.canShuffle ? 6 : 9 })
        .backgroundColor('#800D0C0B').backgroundBlurStyle(BlurStyle.Thin, { colorMode: ThemeColorMode.DARK })
        .borderRadius(16).margin({ bottom: 10 })
      }
    }.width('100%').height((this.wide ? 320 : 214) + 90 * (this.typeScale - 1))
    .borderRadius(this.wide ? 24 : 22).clip(true).shadow({ radius: 18, color: '#40000000', offsetY: 10 })
  }
}
