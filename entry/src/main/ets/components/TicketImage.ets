import { common } from '@kit.AbilityKit'
import { AnimatorResult } from '@kit.ArkUI'
import { styleBars } from '../model/WindowLayout'
import { image } from '@kit.ImageKit'
import { archivePath, loadTicket } from '../model/TicketPhotos'
import { accent, iconColor, ink, muted, paper, RoundAction, surface, themeColor } from './Design'

@ComponentV2
export struct TicketZoom {
  @Require @Param pixels: image.PixelMap
  @Require @Param reduced: boolean
  @Local zoom: number = 1
  @Local moveX: number = 0
  @Local moveY: number = 0
  private startZoom: number = 1
  private startX: number = 0
  private startY: number = 0
  private panelWidth: number = 0
  private panelHeight: number = 0
  private aspect: number = 1
  private zoomAnimator?: AnimatorResult

  aboutToAppear(): void { this.reset() }
  aboutToDisappear(): void { this.stopZoom() }

  @Monitor('pixels')
  reset(): void {
    this.stopZoom()
    this.zoom = 1
    this.moveX = 0
    this.moveY = 0
    try {
      const bounds = this.pixels.getImageInfoSync().size
      this.aspect = bounds.width / Math.max(bounds.height, 1)
    } catch { this.aspect = 1 }
  }

  private move(x: number, y: number): void {
    const displayWidth = Math.min(this.panelWidth, this.panelHeight * this.aspect)
    const displayHeight = displayWidth / this.aspect
    const dx = Math.max(0, (displayWidth * this.zoom - this.panelWidth) / 2)
    const dy = Math.max(0, (displayHeight * this.zoom - this.panelHeight) / 2)
    this.moveX = Math.max(-dx, Math.min(dx, x))
    this.moveY = Math.max(-dy, Math.min(dy, y))
  }

  private stopZoom(): void {
    this.zoomAnimator?.cancel()
    this.zoomAnimator = undefined
  }

  private doubleTap(event: GestureEvent): void {
    if (this.zoomAnimator) {
      this.zoomAnimator.reverse()
      return
    }
    const start = this.zoom
    const end = start > 1 ? 1 : 2.5
    const fromX = this.moveX
    const fromY = this.moveY
    const tap = event.fingerList[0]
    const toX = tap ? (this.panelWidth / 2 - tap.localX) * (end - 1) : 0
    const toY = tap ? (this.panelHeight / 2 - tap.localY) * (end - 1) : 0
    if (this.reduced) {
      this.zoom = end
      this.move(toX, toY)
      return
    }
    const animator = this.getUIContext().createAnimator({
      duration: 240, easing: 'ease-in-out', delay: 0, fill: 'forwards', direction: 'normal',
      iterations: 1, begin: 0, end: 1
    })
    animator.onFrame = (t: number): void => {
      this.zoom = start + (end - start) * t
      this.move(fromX + (toX - fromX) * t, fromY + (toY - fromY) * t)
    }
    animator.onFinish = (): void => { this.zoomAnimator = undefined }
    this.zoomAnimator = animator
    animator.play()
  }

  build() {
    Stack() {
      Image(this.pixels).width('100%').height('100%').objectFit(ImageFit.Contain).draggable(false)
        .scale({ x: this.zoom, y: this.zoom }).translate({ x: this.moveX, y: this.moveY })
        .accessibilityText('票根原图')
    }.width('100%').height('100%').clip(true).id('zoomTicket')
    .onAreaChange((oldArea: Area, area: Area): void => {
      this.panelWidth = Number(area.width)
      this.panelHeight = Number(area.height)
      this.move(this.moveX, this.moveY)
    })
    .gesture(GestureGroup(GestureMode.Parallel,
      TapGesture({ count: 2 }).onAction((event: GestureEvent): void => this.doubleTap(event)),
      PinchGesture({ fingers: 2 }).onActionStart((): void => { this.stopZoom(); this.startZoom = this.zoom })
        .onActionUpdate((event: GestureEvent): void => {
          this.zoom = Math.min(6, Math.max(1, this.startZoom * event.scale))
          this.move(this.moveX, this.moveY)
        }),
      PanGesture().onActionStart((): void => { this.stopZoom(); this.startX = this.moveX; this.startY = this.moveY })
        .onActionUpdate((event: GestureEvent): void => { this.move(this.startX + event.offsetX, this.startY + event.offsetY) })
    ))
  }
}

@ComponentV2
export struct TicketViewer {
  @Require @Param pixels: image.PixelMap
  @Require @Param reduced: boolean
  @Event dismissPhoto: () => void = () => {}

  private updateBars(showing: boolean): void {
    const ui = this.getUIContext()
    const host = ui.getHostContext() as common.UIAbilityContext
    try {
      styleBars(host.windowStage.getMainWindowSync(), showing || (themeColor(ui, paper) & 255) < 128)
    } catch {
      console.warn('票根查看窗口已关闭')
    }
  }

  aboutToAppear(): void { this.updateBars(true) }
  aboutToDisappear(): void { this.updateBars(false) }

  build() {
    Column() {
      Row() {
        Text('票根原图').fontSize(17).fontWeight(600).fontColor(Color.White).layoutWeight(1)
        RoundAction({ symbolImage: $r('sys.symbol.xmark'), labelText: '关闭原图', onBlack: true,
          act: (): void => this.dismissPhoto() }).id('closePhoto')
      }.height(60).width('100%').padding({ left: 20, right: 14 })
      Stack() { TicketZoom({ pixels: this.pixels, reduced: this.reduced }) }.width('100%').layoutWeight(1)
      Text('双击或双指缩放 · 拖动查看').fontColor('#BBFFFFFF').fontSize(13).padding(22)
    }.width('100%').height('100%').backgroundColor('#121110')
  }
}

@ComponentV2
export struct ArchivedTicket {
  @Require @Param recordId: string
  @Require @Param revision: number
  @Require @Param reduced: boolean
  @Local bitmap?: image.PixelMap
  @Local showing: boolean = false

  aboutToAppear(): void { this.load() }

  @Monitor('recordId', 'revision')
  load(): void {
    const host = this.getUIContext().getHostContext()
    if (!host) { return }
    const id = this.recordId
    const revision = this.revision
    this.bitmap = undefined
    loadTicket(archivePath(host.filesDir, id)).then((picture: image.PixelMap): void => {
      if (this.recordId === id && this.revision === revision) { this.bitmap = picture }
    }).catch((): void => {})
  }

  @Builder
  viewer() {
    if (this.bitmap) {
      TicketViewer({ pixels: this.bitmap, reduced: this.reduced, dismissPhoto: (): void => { this.showing = false } })
    }
  }

  build() {
    Column() {
      if (this.bitmap) {
        Row({ space: 14 }) {
          Image(this.bitmap).width(54).height(62).borderRadius(7).objectFit(ImageFit.Cover)
          Column({ space: 4 }) {
            Text('票根原图').fontColor(ink).fontSize(15).fontWeight(FontWeight.Medium)
            Text('仅在本机留档').fontColor(muted).fontSize(12)
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          Image($r('app.media.action_zoom')).width(18).height(18).colorFilter(iconColor(this.getUIContext(), accent))
        }.padding(14).width('100%').backgroundColor(surface).borderRadius($r('app.float.card')).margin({ top: 18 })
        .id('archivedTicket-' + this.recordId).onClick((): void => { this.showing = true })
        .bindContentCover($$this.showing, this.viewer, { enableSafeArea: true, backgroundColor: '#121110',
          modalTransition: this.reduced ? ModalTransition.NONE : ModalTransition.DEFAULT })
      }
    }.width('100%')
  }
}
