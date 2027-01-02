import { LengthMetrics } from '@kit.ArkUI'
import { common } from '@kit.AbilityKit'
import { cachedCoverUri, coverImage } from '../model/FilmCatalog'
import { Film } from '../model/Library'
import { logos } from '../model/Logos'
import { amber, ink, mono, muted, serif, iconColor, themeColor } from './Design'

// 翻过整数页时沿用已显示的海报图层，避免重新解码期间闪回底色。
export function backdropIndices(position: number): number[] {
  const lo = Math.floor(position)
  return position === lo ? [lo] : [lo, lo + 1]
}

@ComponentV2
export struct CoverImage {
  @Require @Param path: string
  @Param pixels: number = 342
  @Param backdrop: boolean = false
  @Param inFlight: boolean = false
  @Event onFallback: (fallback: boolean) => void = (): void => {}
  @Local source: string = ''
  private job: number = 0

  aboutToAppear(): void { this.load() }
  aboutToDisappear(): void { this.job++ }

  @Monitor('path', 'pixels')
  load(): void {
    const job = ++this.job
    if (!this.path) {
      this.source = ''
      this.onFallback(true)
      return
    }
    const host = this.getUIContext().getHostContext() as common.UIAbilityContext
    this.source = cachedCoverUri(host.cacheDir, this.path, this.pixels)
    this.onFallback(!this.source)
    // 飞行层沿用起点已有的封面，清晰大图由下方详情页加载。
    if (this.inFlight && this.source) { return }
    coverImage(host.cacheDir, this.path, this.pixels, (uri: string): void => {
      if (job === this.job && uri) {
        if (uri !== this.source) { this.source = uri }
        this.onFallback(false)
      }
    })
  }

  build() {
    Stack() {
      if (this.source) {
        if (this.backdrop) {
          // 只取背景色，转场时不会闪出另一张清晰海报。
          Image(this.source).objectFit(ImageFit.Cover).width('100%').height('100%')
            .sourceSize({ width: this.getUIContext().px2vp(6), height: this.getUIContext().px2vp(9) })
            .interpolation(ImageInterpolation.High).id('backdrop-' + this.pixels + this.path)
        } else {
          Image(this.source).objectFit(ImageFit.Cover).width('100%').height('100%')
            .syncLoad(this.inFlight).autoResize(!this.inFlight).id('poster-' + this.pixels + this.path)
            .onError((): void => { this.onFallback(true) })
        }
      }
    }.width('100%').height('100%').hitTestBehavior(HitTestMode.None)
  }
}

@ComponentV2
export struct Poster {
  @Require @Param film: Film
  @Require @Param posterWidth: number
  @Param posterHeight: number = 0
  @Param corner: number = 10
  @Param lift: number = 9
  @Param badgeAlpha: number = 0
  @Param inFlight: boolean = false
  @Param pixels: number = 342
  @Local private showLettering: boolean = true

  aboutToAppear(): void { this.syncFallback() }

  @Monitor('film', 'pixels')
  syncFallback(): void {
    const path = this.film.poster?.poster ?? ''
    if (!path) {
      this.showLettering = true
      return
    }
    const host = this.getUIContext().getHostContext() as common.UIAbilityContext
    this.showLettering = !cachedCoverUri(host.cacheDir, path, this.pixels)
  }

  private letterScale(): number {
    return this.film.vertical ? Math.min(0.19, 0.96 / this.film.posterText.split('\n').length) : 0.13
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.showLettering) {
        Text(this.film.posterText).fontSize(this.posterWidth * this.letterScale() + 'vp')
          .lineHeight(this.posterWidth * this.letterScale() * 1.2 + 'vp')
          .fontWeight(FontWeight.Medium).fontFamily(serif).fontColor('#F5FFFFFF')
          .maxLines(6).textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin(this.posterWidth * 0.11)
        Text('影 见').fontSize(Math.max(7, this.posterWidth * 0.065) + 'vp').fontColor('#69FFFFFF')
          .position({ right: this.posterWidth * 0.09, bottom: this.posterWidth * 0.09 })
      }
      if (this.film.poster?.poster) {
        CoverImage({
          path: this.film.poster?.poster ?? '',
          pixels: this.pixels,
          inFlight: this.inFlight,
          onFallback: (fallback: boolean): void => { this.showLettering = fallback }
        })
      }
      if (this.film.upcoming && this.badgeAlpha > 0) {
        Text('待看').fontSize(10).fontColor('#191004').fontWeight(FontWeight.Bold)
          .backgroundColor(amber).borderRadius(16).padding({ left: 7, right: 7, top: 2, bottom: 2 }).opacity(this.badgeAlpha)
          .position(this.posterHeight && this.film.poster?.poster ? { left: 6, top: 6 } : { right: 6, top: 6 })
      }
    }.width(this.posterWidth).height(this.posterHeight || this.posterWidth * 1.5)
    .linearGradient({ angle: 180, colors: [[this.film.topColor, 0], [this.film.bottomColor, 1]] })
    .borderRadius(this.corner).clip(true)
    .shadow({ radius: this.lift, offsetY: this.lift * 0.48, color: '#38000000' })
    .accessibilityGroup(true).accessibilityText(this.film.record.title)
  }
}

@ComponentV2
export struct PosterTile {
  @Require @Param film: Film
  @Require @Param tileWidth: number
  @Require @Param marker: string
  @Require @Param lifted: boolean
  @Param reduced: boolean = true

  build() {
    Column() {
      Poster({ film: this.film, posterWidth: this.tileWidth, badgeAlpha: 1 }).id(this.marker).opacity(this.lifted ? 0 : 1)
      Text(this.film.record.title).fontSize(13).fontColor(ink).fontWeight(FontWeight.Medium)
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).margin({ top: 8, bottom: 3, left: 2, right: 2 })
      Row({ space: 5 }) {
        Text(this.film.shortDate).fontColor(muted).fontFamily(mono).fontSize(11).maxLines(1)
        if (this.film.shortFormat) {
          Row().width(5).height(5).borderRadius(5).backgroundColor(this.film.print.tint)
          Text(this.film.shortFormat).fontSize(11).fontColor(muted).maxLines(1)
            .textOverflow({ overflow: this.reduced ? TextOverflow.Ellipsis : TextOverflow.MARQUEE }).layoutWeight(1)
        }
      }.width('100%').padding({ left: 2, right: 2 })
    }.alignItems(HorizontalAlign.Start).width(this.tileWidth)
  }
}

@ComponentV2
export struct PrintBadge {
  @Param caption: string = ''
  @Param logoName: string | null = null
  @Param tint: string = ''
  @Param onBlack: boolean = false
  @Param suffix: string = ''

  private color(): number {
    const ui = this.getUIContext()
    if (this.onBlack) { return 0xFFFFFFFF }
    if (!this.tint) { return themeColor(ui, muted) }
    const dark = (themeColor(ui, ink) & 255) > 128
    const rgb = parseInt(this.tint.slice(1), 16)
    const channel = (n: number): number => {
      return Math.round(dark ? n * 0.5 + 255 * 0.5 : n * 0.81)
    }
    return 0xFF000000 + channel((rgb >> 16) & 255) * 65536 + channel((rgb >> 8) & 255) * 256 + channel(rgb & 255)
  }

  private backdrop(): string {
    return this.onBlack ? '#00FFFFFF' : (this.tint ? '#20' + this.tint.slice(1) : '#2578716C')
  }

  build() {
    Row() {
      if (this.logoName && logos.has(this.logoName)) {
        Image(logos.get(this.logoName)!.source)
          .width(Math.min(90, 10 * logos.get(this.logoName)!.ratio)).height(10)
          .objectFit(ImageFit.Contain).flexShrink(1).fillColor(this.color()).renderMode(ImageRenderMode.Template)
          .colorFilter(iconColor(this.getUIContext(), this.color()))
          .accessibilityText(this.caption)
        if (this.suffix) {
          Text(this.suffix).fontSize(11).fontColor(this.color()).maxLines(1).margin({ left: 4 })
            .textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
        }
      } else {
        Text(this.caption).fontSize(11).fontColor(this.color()).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis }).fontWeight(FontWeight.Medium)
      }
    }.constraintSize({ minHeight: 20 }).padding({ left: 6, right: 6, top: 3, bottom: 3 })
    .backgroundColor(this.backdrop()).borderRadius(20)
    .border({ width: this.onBlack ? 0.8 : 0, color: '#70FFFFFF' })
  }
}

@ComponentV2
export struct CompactTags {
  @Require @Param film: Film
  @Param onBlack: boolean = false

  @Computed
  get mainTitle(): string {
    if (this.film.print.merged) { return this.film.record.special ?? '' }
    if (!this.film.print.primaryLogo && this.film.print.extra) {
      return ((this.film.print.dimension ?? '') + ' ' + this.film.print.extra).trim()
    }
    return this.film.print.dimension ?? ''
  }

  @Computed
  get variant(): string {
    if (!this.onBlack || this.film.print.primaryLogo === 'format-cinity-led') { return '' }
    return (this.film.print.merged ? this.film.print.variant : this.film.print.extra) ?? ''
  }

  build() {
    Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center, space: { main: LengthMetrics.vp(4), cross: LengthMetrics.vp(6) } }) {
      if (this.film.print.primaryLogo || this.mainTitle) {
        PrintBadge({ caption: this.mainTitle || this.film.record.format, logoName: this.film.print.primaryLogo,
          tint: !this.film.print.primaryLogo && this.mainTitle === this.film.print.dimension ? '' : this.film.print.listTint,
          onBlack: this.onBlack, suffix: this.variant }).constraintSize({ maxWidth: '100%' })
      }
      if (this.film.print.dimension && (this.film.print.primaryLogo || this.film.print.merged)) {
        PrintBadge({ caption: this.film.print.dimension, onBlack: this.onBlack })
      }
      if (!this.film.print.merged && this.film.record.special) {
        PrintBadge({ caption: this.film.record.special, logoName: this.film.print.hallLogo,
          tint: this.film.print.hallColor, onBlack: this.onBlack, suffix: this.onBlack ? this.film.print.variant ?? '' : '' })
      }
      ForEach(this.film.print.summarySounds, (logo: string) => {
        PrintBadge({ caption: this.film.record.format, logoName: logo, tint: this.film.print.filmColor, onBlack: this.onBlack })
      }, (logo: string): string => logo)
    }.width('100%').height(23).clip(true)
  }
}
