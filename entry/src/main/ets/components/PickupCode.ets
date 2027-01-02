import { common } from '@kit.AbilityKit'
import { UIContext, window } from '@kit.ArkUI'
import { image } from '@kit.ImageKit'
import { Film } from '../model/Library'
import { cropPickupCode, loadPickupCodes, peekPickupCodes, PickupBox, pickupPlaceSummary, PickupReady } from '../model/PickupCodes'
import { archivePath, loadTicket } from '../model/TicketPhotos'
import { styleBars, WindowInsets } from '../model/WindowLayout'
import { accent, amber, Chevron, ink, isDark, line, mono, muted, onAccent, paper, RoundAction, serif, surface, themeColor } from './Design'
import { TicketZoom } from './TicketImage'

function accentAlpha(ui: UIContext, alphaByte: number): number {
  return ((alphaByte & 0xFF) * 0x1000000) + (themeColor(ui, accent) & 0xFFFFFF)
}

@ComponentV2
export struct QrGlyph {
  @Param glyphSize: number = 20
  @Param tint: ResourceColor = ink

  @Computed
  get unit(): number { return this.glyphSize / 24 }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      // 左上定位角框
      Row().width(7 * this.unit).height(7 * this.unit)
        .border({ width: 1.9 * this.unit, color: this.tint }).borderRadius(1.2 * this.unit)
        .position({ x: 3 * this.unit, y: 3 * this.unit })
      Row().width(2.4 * this.unit).height(2.4 * this.unit).backgroundColor(this.tint)
        .position({ x: 5.3 * this.unit, y: 5.3 * this.unit })
      // 右上定位角框
      Row().width(7 * this.unit).height(7 * this.unit)
        .border({ width: 1.9 * this.unit, color: this.tint }).borderRadius(1.2 * this.unit)
        .position({ x: 14 * this.unit, y: 3 * this.unit })
      Row().width(2.4 * this.unit).height(2.4 * this.unit).backgroundColor(this.tint)
        .position({ x: 16.3 * this.unit, y: 5.3 * this.unit })
      // 左下定位角框
      Row().width(7 * this.unit).height(7 * this.unit)
        .border({ width: 1.9 * this.unit, color: this.tint }).borderRadius(1.2 * this.unit)
        .position({ x: 3 * this.unit, y: 14 * this.unit })
      Row().width(2.4 * this.unit).height(2.4 * this.unit).backgroundColor(this.tint)
        .position({ x: 5.3 * this.unit, y: 16.3 * this.unit })
      // 右下码点
      Row().width(2.5 * this.unit).height(2.5 * this.unit).backgroundColor(this.tint)
        .position({ x: 14 * this.unit, y: 14 * this.unit })
      Row().width(2.5 * this.unit).height(2.5 * this.unit).backgroundColor(this.tint)
        .position({ x: 18.5 * this.unit, y: 14 * this.unit })
      Row().width(2.5 * this.unit).height(2.5 * this.unit).backgroundColor(this.tint)
        .position({ x: 14 * this.unit, y: 18.5 * this.unit })
      Row().width(2.5 * this.unit).height(2.5 * this.unit).backgroundColor(this.tint)
        .position({ x: 18.5 * this.unit, y: 18.5 * this.unit })
    }.width(this.glyphSize).height(this.glyphSize).accessibilityLevel('no')
  }
}

@ComponentV2
export struct HomePickupBanner {
  @Require @Param pickups: PickupReady[]
  @Param wide: boolean = false
  @Param narrow: boolean = false
  @Event onOpenPickup: (ready: PickupReady) => void = (): void => {}

  @Computed
  get primary(): PickupReady | undefined {
    return this.pickups.length > 0 ? this.pickups[0] : undefined
  }

  @Computed
  get secondaryPickups(): PickupReady[] {
    return this.pickups.length > 1 ? this.pickups.slice(1) : []
  }

  private badgeText(film: Film): string {
    return film.relativeDate ? '待看取票 · ' + film.relativeDate : '待看取票'
  }

  private placeText(film: Film): string {
    const place = pickupPlaceSummary(film)
    return place.length > 0 ? place : film.fullDate
  }

  private chipText(film: Film): string {
    return film.relativeDate ? film.record.title + ' · ' + film.relativeDate : film.record.title
  }

  build() {
    Column({ space: 8 }) {
      if (this.primary) {
        Row({ space: 12 }) {
          Stack({ alignContent: Alignment.Center }) {
            QrGlyph({ glyphSize: this.narrow ? 20 : 22, tint: accent })
          }.width(this.narrow ? 36 : 42).height(this.narrow ? 36 : 42).borderRadius(12)
          .backgroundColor(accentAlpha(this.getUIContext(), isDark(this.getUIContext()) ? 0x2E : 0x1F))
          Column({ space: 2 }) {
            Text(this.badgeText(this.primary.film)).fontColor(accent).fontSize(11).lineHeight(14)
              .fontWeight(FontWeight.Bold).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.primary.film.record.title).fontColor(ink).fontSize(this.narrow ? 14 : 15).lineHeight(19)
              .fontWeight(FontWeight.Bold).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.placeText(this.primary.film)).fontColor(muted).fontSize(12).lineHeight(16)
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          Row() {
            Text('亮码').fontColor(onAccent).fontSize(12).fontWeight(FontWeight.Bold).maxLines(1)
          }.borderRadius(20).backgroundColor(accent)
          .padding({ left: this.narrow ? 10 : 12, right: this.narrow ? 10 : 12, top: 6, bottom: 6 })
        }.width('100%').borderRadius(this.wide ? 20 : 18).backgroundColor(surface)
        .border({ width: 1, color: accentAlpha(this.getUIContext(), 0x57) })
        .padding({ left: this.narrow ? 12 : 14, right: this.narrow ? 12 : 14,
          top: this.narrow ? 10 : 12, bottom: this.narrow ? 10 : 12 })
        .alignItems(VerticalAlign.Center).id('homePickup')
        .accessibilityGroup(true).accessibilityText('出示' + this.primary.film.record.title + '取票码')
        .onClick((): void => {
          if (this.primary) { this.onOpenPickup(this.primary) }
        })
      }
      if (this.secondaryPickups.length > 0) {
        Scroll() {
          Row({ space: 8 }) {
            ForEach(this.secondaryPickups, (item: PickupReady) => {
              Row({ space: 5 }) {
                QrGlyph({ glyphSize: 13, tint: accent })
                Text(this.chipText(item.film)).fontColor(ink).fontSize(12).maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }.borderRadius(20).backgroundColor(surface).border({ width: 0.8, color: line })
              .padding({ left: 10, right: 10, top: 6, bottom: 6 }).alignItems(VerticalAlign.Center)
              .id('homePickup-' + item.film.record.id)
              .accessibilityGroup(true).accessibilityText('出示' + item.film.record.title + '取票码')
              .onClick((): void => { this.onOpenPickup(item) })
            }, (item: PickupReady): string => item.film.record.id)
          }
        }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).width('100%').align(Alignment.Start)
      }
    }.width('100%').padding({ left: this.narrow ? 10 : 16, right: this.narrow ? 10 : 16, top: 6, bottom: 10 })
  }
}

@ComponentV2
export struct DetailPickupCard {
  @Require @Param film: Film
  @Require @Param revision: number
  @Require @Param reduced: boolean
  @Require @Param insets: WindowInsets
  @Event onOpenChange: (open: boolean) => void = (): void => {}
  @Local codes: PickupBox[] = []
  @Local showing: boolean = false
  private loadJob: number = 0

  aboutToAppear(): void { this.refreshCodes() }

  aboutToDisappear(): void {
    this.loadJob++
    if (this.showing) {
      this.showing = false
      this.onOpenChange(false)
    }
  }

  @Monitor('film', 'revision')
  refreshCodes(): void {
    const job = ++this.loadJob
    if (!this.film.upcoming) {
      this.codes = []
      if (this.showing) {
        this.showing = false
        this.onOpenChange(false)
      }
      return
    }
    const host = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined
    if (!host) { return }
    const id = this.film.record.id
    const cached = peekPickupCodes(host.filesDir, id)
    if (cached !== undefined) {
      this.codes = cached
      if (cached.length === 0 && this.showing) {
        this.showing = false
        this.onOpenChange(false)
      }
      return
    }
    loadPickupCodes(host.filesDir, id).then((found: PickupBox[]): void => {
      if (job !== this.loadJob) { return }
      this.codes = found
      if (found.length === 0 && this.showing) {
        this.showing = false
        this.onOpenChange(false)
      }
    }).catch((): void => {
      if (job === this.loadJob) { this.codes = [] }
    })
  }

  private subtitleText(): string {
    return this.codes.length > 1
      ? '已识别 ' + this.codes.length + ' 个取票码 · 点击自动高亮屏幕'
      : '已识别取票二维码 · 点击自动高亮屏幕'
  }

  @Builder
  viewer() {
    if (this.film.upcoming && this.codes.length > 0) {
      PickupViewer({
        pickups: [{ film: this.film, codes: this.codes }],
        initialId: this.film.record.id,
        revision: this.revision,
        reduced: this.reduced,
        insets: this.insets,
        onDismiss: (): void => {
          this.showing = false
          this.onOpenChange(false)
        }
      })
    }
  }

  build() {
    Column() {
      if (this.film.upcoming && this.codes.length > 0) {
        Row({ space: 12 }) {
          Stack({ alignContent: Alignment.Center }) {
            QrGlyph({ glyphSize: 21, tint: onAccent })
          }.width(40).height(40).borderRadius(11).backgroundColor(accent)
          Column({ space: 2 }) {
            Text('出示取票码').fontColor(ink).fontSize(15).fontWeight(FontWeight.Bold)
            Text(this.subtitleText()).fontColor(muted).fontSize(12).maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          Chevron({ tint: accent, side: 12 })
        }.width('100%').borderRadius($r('app.float.card'))
        .backgroundColor(accentAlpha(this.getUIContext(), isDark(this.getUIContext()) ? 0x29 : 0x1A))
        .border({ width: 1, color: accentAlpha(this.getUIContext(), 0x61) })
        .padding({ left: 14, right: 14, top: 12, bottom: 12 }).margin({ bottom: 16 })
        .alignItems(VerticalAlign.Center).id('detailPickup')
        .accessibilityGroup(true).accessibilityText('出示取票码')
        .onClick((): void => {
          this.showing = true
          this.onOpenChange(true)
        })
        .bindContentCover($$this.showing, this.viewer, {
          enableSafeArea: true,
          backgroundColor: '#121110',
          modalTransition: this.reduced ? ModalTransition.NONE : ModalTransition.DEFAULT,
          onDisappear: (): void => { this.onOpenChange(false) }
        })
      }
    }.width('100%')
  }
}

@ComponentV2
export struct PickupViewer {
  @Require @Param pickups: PickupReady[]
  @Require @Param initialId: string
  @Require @Param revision: number
  @Require @Param reduced: boolean
  @Require @Param insets: WindowInsets
  @Param allowDetail: boolean = false
  @Event onOpenDetail: (id: string) => void = (): void => {}
  @Event onDismiss: () => void = (): void => {}

  @Local filmIndex: number = 0
  @Local codeIndex: number = 0
  @Local showOriginal: boolean = false
  @Local fullBitmap?: image.PixelMap = undefined
  @Local croppedBitmap?: image.PixelMap = undefined
  @Local private stageHeight: number = 0

  private active: boolean = false
  private photoJob: number = 0
  private cropJob: number = 0
  private loadedPhotoKey: string = ''
  private targetWindow?: window.Window = undefined
  private previousBrightness: number = -1
  private previousKeepScreenOn: boolean = false

  @Computed
  get currentReady(): PickupReady | undefined {
    if (this.pickups.length === 0) { return undefined }
    const idx = Math.max(0, Math.min(this.filmIndex, this.pickups.length - 1))
    return this.pickups[idx]
  }

  @Computed
  get currentBox(): PickupBox | undefined {
    const ready = this.currentReady
    if (!ready || ready.codes.length === 0) { return undefined }
    const idx = Math.max(0, Math.min(this.codeIndex, ready.codes.length - 1))
    return ready.codes[idx]
  }

  @Computed
  get codeIndices(): number[] {
    const count = this.currentReady?.codes.length ?? 0
    const list: number[] = []
    for (let i = 0; i < count; i++) { list.push(i) }
    return list
  }

  @Computed
  get cardMaxWidth(): number {
    if (this.stageHeight <= 0) { return 310 }
    return Math.min(310, Math.max(160, this.stageHeight - 180))
  }

  aboutToAppear(): void {
    this.active = true
    this.syncSelection(true)
    this.updateBars(true)
    this.boostBrightness()
  }

  aboutToDisappear(): void {
    this.active = false
    this.photoJob++
    this.cropJob++
    this.releaseCropped()
    this.releaseFull()
    this.restoreBrightness()
    this.updateBars(false)
  }

  @Monitor('pickups', 'initialId', 'revision')
  onInputsChange(): void {
    this.syncSelection(false)
  }

  private syncSelection(useInitial: boolean): void {
    if (this.pickups.length === 0) {
      this.releaseCropped()
      this.releaseFull()
      this.loadedPhotoKey = ''
      return
    }
    if (useInitial) {
      const found = this.pickups.findIndex((item: PickupReady): boolean => item.film.record.id === this.initialId)
      this.filmIndex = found >= 0 ? found : 0
      this.codeIndex = 0
      this.showOriginal = false
    } else if (this.filmIndex >= this.pickups.length) {
      this.filmIndex = 0
      this.codeIndex = 0
      this.showOriginal = false
    }
    const ready = this.currentReady
    if (ready && this.codeIndex >= ready.codes.length) {
      this.codeIndex = 0
    }
    this.loadCurrentPhoto()
  }

  private selectFilm(index: number): void {
    if (index === this.filmIndex || index < 0 || index >= this.pickups.length) { return }
    this.filmIndex = index
    this.codeIndex = 0
    this.showOriginal = false
    this.loadCurrentPhoto()
  }

  private selectCode(index: number): void {
    const ready = this.currentReady
    if (!ready || index === this.codeIndex || index < 0 || index >= ready.codes.length) { return }
    this.codeIndex = index
    this.refreshCrop()
  }

  private releaseCropped(): void {
    const prev = this.croppedBitmap
    this.croppedBitmap = undefined
    if (prev) {
      prev.release().catch((): void => {})
    }
  }

  private releaseFull(): void {
    const prev = this.fullBitmap
    this.fullBitmap = undefined
    if (prev) {
      prev.release().catch((): void => {})
    }
  }

  private loadCurrentPhoto(): void {
    const ready = this.currentReady
    const host = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined
    if (!ready || !host) { return }
    const key = ready.film.record.id + ':' + this.revision
    if (key === this.loadedPhotoKey && this.fullBitmap) {
      this.refreshCrop()
      return
    }
    this.loadedPhotoKey = key
    const job = ++this.photoJob
    this.cropJob++
    this.releaseCropped()
    this.releaseFull()
    loadTicket(archivePath(host.filesDir, ready.film.record.id)).then((picture: image.PixelMap): void => {
      if (!this.active || job !== this.photoJob) {
        picture.release().catch((): void => {})
        return
      }
      this.fullBitmap = picture
      this.refreshCrop()
    }).catch((): void => {})
  }

  private refreshCrop(): void {
    const source = this.fullBitmap
    const box = this.currentBox
    const job = ++this.cropJob
    if (!source || !box) {
      this.releaseCropped()
      return
    }
    cropPickupCode(source, box).then((cropped: image.PixelMap): void => {
      if (!this.active || job !== this.cropJob) {
        cropped.release().catch((): void => {})
        return
      }
      const prev = this.croppedBitmap
      this.croppedBitmap = cropped
      if (prev) { prev.release().catch((): void => {}) }
    }).catch((): void => {
      if (this.active && job === this.cropJob) { this.releaseCropped() }
    })
  }

  private updateBars(showing: boolean): void {
    const ui = this.getUIContext()
    const host = ui.getHostContext() as common.UIAbilityContext | undefined
    if (!host) { return }
    try {
      styleBars(host.windowStage.getMainWindowSync(), showing || (themeColor(ui, paper) & 255) < 128)
    } catch {
      console.warn('取票码窗口已关闭')
    }
  }

  private async boostBrightness(): Promise<void> {
    const host = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined
    if (!host) { return }
    try {
      const win = await window.getLastWindow(host)
      if (!this.active) { return }
      this.targetWindow = win
      try {
        const props = win.getWindowProperties()
        this.previousBrightness = props.brightness >= 0 && props.brightness <= 1 ? props.brightness : -1
        this.previousKeepScreenOn = props.isKeepScreenOn
      } catch {
        this.previousBrightness = -1
        this.previousKeepScreenOn = false
      }
      await win.setWindowBrightness(1)
      await win.setWindowKeepScreenOn(true)
    } catch {
      console.warn('暂时无法调高取票码窗口亮度')
    }
  }

  private restoreBrightness(): void {
    const win = this.targetWindow
    this.targetWindow = undefined
    if (win) {
      win.setWindowBrightness(this.previousBrightness).catch((): void => {})
      win.setWindowKeepScreenOn(this.previousKeepScreenOn).catch((): void => {})
    }
  }

  private dateLine(film: Film): string {
    return film.relativeDate ? film.relativeDate + ' · ' + film.fullDate : film.fullDate
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.Center }) {
        Text(this.showOriginal ? '票根原图' : '取票码').fontSize(17).fontWeight(600).fontColor(Color.White)
        Row() {
          if (this.showOriginal) {
            Button('返回取票码').fontColor(amber).fontSize(15).fontWeight(FontWeight.Medium)
              .backgroundColor(Color.Transparent).id('pickupBackToCode')
              .onClick((): void => { this.showOriginal = false })
          }
          Blank()
          RoundAction({ symbolImage: $r('sys.symbol.xmark'), labelText: '关闭取票码', onBlack: true,
            act: (): void => this.onDismiss() }).id('closePickup')
        }.width('100%').alignItems(VerticalAlign.Center)
      }.width('100%').height(60).padding({ left: 16, right: 14 })

      if (this.showOriginal && this.fullBitmap) {
        Stack() {
          TicketZoom({ pixels: this.fullBitmap, reduced: this.reduced })
        }.width('100%').layoutWeight(1).id('pickupOriginalImage')
        Text('双击或双指缩放 · 拖动查看').fontColor('#B3FFFFFF').fontSize(13).padding(22)
      } else if (this.currentReady) {
        Scroll() {
          Column() {
            if (this.pickups.length > 1) {
              Scroll() {
                Row({ space: 8 }) {
                  ForEach(this.pickups, (item: PickupReady, idx: number) => {
                    Text(item.film.record.title)
                      .borderRadius(20)
                      .backgroundColor(idx === this.filmIndex ? amber : '#1FFFFFFF')
                      .fontColor(idx === this.filmIndex ? Color.Black : Color.White)
                      .fontSize(12).fontWeight(FontWeight.Medium).maxLines(1)
                      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                      .onClick((): void => this.selectFilm(idx))
                  }, (item: PickupReady): string => item.film.record.id)
                }
              }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
              .margin({ bottom: 18 })
            }

            Column({ space: 12 }) {
              Stack({ alignContent: Alignment.Center }) {
                if (this.croppedBitmap) {
                  Image(this.croppedBitmap).width('100%').height('100%').objectFit(ImageFit.Contain)
                    .interpolation(ImageInterpolation.None).draggable(false).accessibilityText('取票二维码')
                } else {
                  LoadingProgress().width(32).height(32).color(accent)
                }
              }.width('100%').aspectRatio(this.currentBox && !this.currentBox.twoD ? 2.2 : 1)
              if (this.currentBox?.displayText) {
                Text(this.currentBox.displayText).id('pickupCodeText').fontColor('#1C1917')
                  .fontFamily(mono).fontSize(17).fontWeight(FontWeight.Bold).letterSpacing(1.5)
                  .textAlign(TextAlign.Center)
              }
            }.width('100%').constraintSize({ maxWidth: this.cardMaxWidth }).borderRadius(24).backgroundColor(Color.White)
            .padding(22).alignItems(HorizontalAlign.Center).id('pickupQrCard')

            if (this.codeIndices.length > 1) {
              Row({ space: 8 }) {
                ForEach(this.codeIndices, (idx: number) => {
                  Text('取票码 ' + (idx + 1))
                    .borderRadius(20)
                    .backgroundColor(idx === this.codeIndex ? amber : '#1FFFFFFF')
                    .fontColor(idx === this.codeIndex ? Color.Black : Color.White)
                    .fontSize(12).fontWeight(FontWeight.Medium)
                    .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                    .id('pickupCodeTab-' + idx)
                    .onClick((): void => this.selectCode(idx))
                }, (idx: number): string => 'code-' + idx)
              }.margin({ top: 14 })
            }

            Text(this.currentReady.film.record.title).fontColor(Color.White).fontFamily(serif)
              .fontSize(22).fontWeight(FontWeight.Bold).textAlign(TextAlign.Center)
              .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).margin({ top: 22 })
            Text(this.dateLine(this.currentReady.film)).fontColor(amber).fontFamily(mono).fontSize(13)
              .textAlign(TextAlign.Center).margin({ top: 6 })
            if (pickupPlaceSummary(this.currentReady.film).length > 0) {
              Text(pickupPlaceSummary(this.currentReady.film)).fontColor('#C7FFFFFF').fontSize(14)
                .textAlign(TextAlign.Center).margin({ top: 4 })
            }

            Row({ space: 12 }) {
              if (this.fullBitmap) {
                Button('查看原图', { type: ButtonType.Capsule }).id('pickupOriginal')
                  .fontColor(Color.White).fontSize(14).fontWeight(FontWeight.Medium)
                  .backgroundColor(Color.Transparent).border({ width: 1, color: '#47FFFFFF' })
                  .height(40).padding({ left: 18, right: 18 })
                  .onClick((): void => { this.showOriginal = true })
              }
              if (this.allowDetail) {
                Button('场次详情', { type: ButtonType.Capsule }).id('pickupDetail')
                  .fontColor(amber).fontSize(14).fontWeight(FontWeight.Medium)
                  .backgroundColor(Color.Transparent).height(40).padding({ left: 16, right: 16 })
                  .onClick((): void => {
                    const id = this.currentReady?.film.record.id ?? ''
                    this.onDismiss()
                    if (id) { this.onOpenDetail(id) }
                  })
              }
            }.margin({ top: 24 })
          }.width('100%').constraintSize({ minHeight: '100%' }).justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center).padding({ left: 24, right: 24, top: 12, bottom: 12 })
        }.width('100%').layoutWeight(1).scrollBar(BarState.Off)
        .onAreaChange((_oldArea: Area, area: Area): void => {
          this.stageHeight = Number(area.height)
        })

        Text('已自动调高屏幕亮度 · 请将二维码对准取票机扫描区').fontColor('#8CFFFFFF')
          .fontSize(12).textAlign(TextAlign.Center).padding({ left: 16, right: 16, top: 8, bottom: 18 })
      }
    }.width('100%').height('100%').backgroundColor('#121110')
    .padding({ top: this.insets.top, bottom: this.insets.bottom, left: this.insets.left, right: this.insets.right })
    .id('pickupDialog')
  }
}
