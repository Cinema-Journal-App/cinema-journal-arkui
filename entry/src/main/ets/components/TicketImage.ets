import { common } from '@kit.AbilityKit'
import { styleBars } from '../model/WindowLayout'
import { image } from '@kit.ImageKit'
import { archivePath, loadTicket } from '../model/TicketPhotos'
import { accent, iconColor, ink, muted, paper, RoundAction, surface, themeColor } from './Design'

@ComponentV2
export struct TicketZoom {
  @Require @Param pixels: image.PixelMap
  @Local zoom: number = 1
  @Local moveX: number = 0
  @Local moveY: number = 0
  private startZoom: number = 1
  private startX: number = 0
  private startY: number = 0
  private panelWidth: number = 0
  private panelHeight: number = 0
  private aspect: number = 1

  aboutToAppear(): void { this.reset() }

  @Monitor('pixels')
  reset(): void {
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
      TapGesture({ count: 2 }).onAction((): void => {
        this.zoom = this.zoom > 1 ? 1 : 2.5
        this.move(0, 0)
      }),
      PinchGesture({ fingers: 2 }).onActionStart((): void => { this.startZoom = this.zoom })
        .onActionUpdate((event: GestureEvent): void => {
          this.zoom = Math.min(6, Math.max(1, this.startZoom * event.scale))
          this.move(this.moveX, this.moveY)
        }),
      PanGesture().onActionStart((): void => { this.startX = this.moveX; this.startY = this.moveY })
        .onActionUpdate((event: GestureEvent): void => { this.move(this.startX + event.offsetX, this.startY + event.offsetY) })
    ))
  }
}

@ComponentV2
export struct TicketViewer {
  @Require @Param pixels: image.PixelMap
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
        RoundAction({ symbolImage: $r('sys.media.ohos_ic_public_close'), labelText: '关闭原图', frosted: false,
          diameter: 44, glyphSize: 22, circleColor: '#FFFDF8', tint: 0xFF1C1917, act: (): void => this.dismissPhoto() }).id('closePhoto')
      }.height(60).width('100%').padding({ left: 20, right: 14 })
      Stack() { TicketZoom({ pixels: this.pixels }) }.width('100%').layoutWeight(1)
      Text('双击或双指缩放 · 拖动查看').fontColor('#BBFFFFFF').fontSize(13).padding(22)
    }.width('100%').height('100%').backgroundColor('#121110')
  }
}

@ComponentV2
export struct ArchivedTicket {
  @Require @Param recordId: string
  @Require @Param revision: number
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
    if (this.bitmap) { TicketViewer({ pixels: this.bitmap, dismissPhoto: (): void => { this.showing = false } }) }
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
        .bindContentCover($$this.showing, this.viewer, { enableSafeArea: true, backgroundColor: '#121110' })
      }
    }.width('100%')
  }
}
